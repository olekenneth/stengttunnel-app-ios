//
//  LiveConnection.swift
//  Stengt tunnel
//
//  The connection to the live service for one tunnel, while its screen is
//  open: who else is watching or stands in the queue, our own mark in the
//  queue, and reactions as they happen.
//
//  The service has a small daily budget shared with the website, so the
//  rules are strict: connect only from the tunnel's own screen, give up after
//  a few attempts, and never try again when the service says "not now".
//

import CoreLocation
import Foundation
import Network
import SwiftUI

/// One emoji on its way up the screen.
struct Flyer: Identifiable, Equatable {
    let id = UUID()
    let reaction: Reaction
    /// Our own are a little bigger.
    let own: Bool
    let size: CGFloat
    /// More than one when many come at once: shown as "×12".
    var count = 1
    /// Sideways spread, -1 to 1.
    let drift: Double
}

@MainActor
final class LiveConnection: ObservableObject {
    /// The address of the service, and the origin it expects from its clients.
    private static let endpoint = "wss://live.stengttunnel.no/ws/"
    private static let origin = "https://stengttunnel.no"

    /// At most this many emojis fly at once.
    private static let maxFlying = 16
    /// How many times a card that gave up may start over, when the network or the app comes back.
    private static let maxRevivals = 3
    private static let activityInterval: TimeInterval = 60
    /// The phone is near the tunnel within this many metres.
    private static let nearby = 2000.0

    let slug: String

    /// Nil until the service has answered; the card is hidden until then.
    @Published private(set) var state: LiveState?
    @Published private(set) var flyers: [Flyer] = []
    /// Our own last reaction that was sent, while it counts.
    @Published private(set) var mine: Reaction?
    /// Moves every 15 seconds, so old reactions drop out of the counts.
    @Published private(set) var tick = Date()
    /// Our own "In the queue here", while it is on.
    @Published private(set) var marker: QueueMarker?
    /// The button waits for the position.
    @Published private(set) var isMarking = false
    /// The phone moves: is it a passenger who presses?
    @Published var asksPassenger = false
    /// The reaction most have pressed, for a moment when the screen is opened.
    @Published private(set) var feeling: Reaction?
    /// How far the counts have counted up when the screen is opened; 1 is the real number.
    @Published private(set) var counted = 1.0
    @Published private var appUsers = 0

    /// The server's clock minus this device's, in milliseconds.
    private var offset: Double = 0
    private var task: URLSessionWebSocketTask?
    private var loop: Task<Void, Never>?
    private var keepAlive: Task<Void, Never>?
    private var attempts = 0
    private var givenUp = false
    private var wanted = false
    private var echo = EchoFilter()
    private var lastSent = Date.distantPast
    private var blockedUntil = Date.distantPast
    private var mineUntil = Date.distantPast

    /// Told "not now" or refused: not tried again on this screen.
    private var final = false
    private var wasLive = false
    private var revivals = 0
    private var network: NWPathMonitor?
    private var networkWasAway = false
    /// Our mark has been told to the service on this connection.
    private var greeted = false
    private var lastHeard = Date()
    private var pinged: Date?

    private var sight = QueueMarker.Sight.unclear
    private var lastSeenClosed: Date?
    private let position = QueuePosition()
    private var drive = DriveWatch()
    /// Pressed by a passenger on the move: not followed, it would end at once.
    private var ignoresDriving = false
    /// "Near" or not, while the question about being a passenger is open.
    private var unconfirmed: Bool?
    private var activityAsked = Date.distantPast
    private var activityAt = Date.distantPast
    private var arrived = false

    private var markerKey: String { "queueMarker:" + slug }

    init(slug: String) {
        self.slug = slug
        if !DebugLaunch.live, let data = UserDefaults.standard.data(forKey: markerKey) {
            marker = (try? JSONDecoder().decode(QueueMarker.self, from: data)).flatMap { $0.isOn(Date()) ? $0 : nil }
        }
    }

    /// The cars on the edge of the card.
    var cars: Int {
        guard let summary else { return 0 }
        let apps = Date().timeIntervalSince(activityAt) < 180 ? appUsers / QueuePicture.appUsersPerPerson : 0
        let count = QueuePicture.cars(for: apps + max(summary.others, summary.queueing))
        return marker == nil ? count : max(count, 1)
    }

    /// The cars drive when the tunnel is not closed and nobody says they stand in a queue.
    func carsDrive(tunnelClosed: Bool) -> Bool {
        !tunnelClosed && marker == nil && (summary?.queueing ?? 0) == 0
    }

    var summary: LiveSummary? {
        guard let state else { return nil }
        return LiveSummary(state: state, serverNow: tick.timeIntervalSince1970 * 1000 + offset)
    }

    // MARK: - Connecting

    func start() {
        wanted = true
        if DebugLaunch.live {
            startDemo()
            return
        }
        watchNetwork()
        guard loop == nil, !final else { return }
        if givenUp {
            revivals += 1
            givenUp = false
        }
        attempts = 0
        loop = Task { [weak self] in
            await self?.run()
        }
        keepAlive?.cancel()
        keepAlive = Task { [weak self] in
            var seconds = 0.0
            while !Task.isCancelled {
                await self?.askActivity()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                seconds += 15
                self.tick = Date()
                if self.mine != nil, Date() > self.mineUntil {
                    self.mine = nil
                }
                self.checkMarker()
                // A ping without an answer: the line is dead, though nothing closed it.
                if let pinged = self.pinged, self.lastHeard < pinged {
                    self.pinged = nil
                    self.task?.cancel()
                } else if seconds >= LiveProtocol.pingInterval {
                    seconds = 0
                    self.pinged = Date()
                    self.send(LiveProtocol.ping)
                }
            }
        }
    }

    func stop() {
        wanted = false
        loop?.cancel()
        loop = nil
        keepAlive?.cancel()
        keepAlive = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        attempts = 0
        flyers = []
        greeted = false
        pinged = nil
        network?.cancel()
        network = nil
        // What the status says must be seen anew when the screen comes back.
        sight = .unclear
        position.unfollow()
    }

    /// Starts over when the network returns after the card gave up, as in a queue without coverage.
    private func watchNetwork() {
        guard network == nil else { return }
        let monitor = NWPathMonitor()
        network = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let isHere = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let returned = isHere && self.networkWasAway
                self.networkWasAway = !isHere
                if returned, self.wanted, self.givenUp { self.start() }
            }
        }
        monitor.start(queue: .main)
    }

    private func askActivity() async {
        guard Date().timeIntervalSince(activityAsked) >= Self.activityInterval else { return }
        activityAsked = Date()
        if let users = try? await APIClient.shared.activity(slug: slug) {
            appUsers = users
            activityAt = Date()
        }
    }

    private func run() async {
        guard let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: Self.endpoint + encoded) else { return }

        while wanted, !Task.isCancelled {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue(Self.origin, forHTTPHeaderField: "Origin")
            let socket = URLSession.shared.webSocketTask(with: request)
            task = socket
            greeted = false
            pinged = nil
            socket.resume()

            do {
                while !Task.isCancelled {
                    if case .string(let text) = try await socket.receive() {
                        handle(text)
                    }
                }
            } catch {
                // Closed, refused or no network: decided below.
            }
            guard wanted, !Task.isCancelled else { return }

            let refused = (socket.response as? HTTPURLResponse).map { $0.statusCode >= 400 } ?? false
            if socket.closeCode.rawValue == LiveProtocol.closedForNow || refused {
                giveUp(forGood: true)
                return
            }
            attempts += 1
            if attempts > LiveProtocol.maxAttempts {
                giveUp()
                return
            }
            let wait = LiveProtocol.backoff(attempt: attempts) + Double.random(in: 0...1)
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    /// The card goes away. It may come back with the network or the app, unless the service said no.
    private func giveUp(forGood: Bool = false) {
        givenUp = true
        final = forGood || !wasLive || revivals >= Self.maxRevivals
        state = nil
        keepAlive?.cancel()
        keepAlive = nil
        loop = nil
        task = nil
    }

    private func send(_ text: String) {
        task?.send(.string(text)) { _ in }
    }

    // MARK: - Messages

    private func handle(_ text: String) {
        lastHeard = Date()
        guard let message = LiveProtocol.parse(text) else { return }
        switch message {
        case .state(let new):
            attempts = 0
            offset = new.now - Date().timeIntervalSince1970 * 1000
            tick = Date()
            state = new
            wasLive = true
            if !greeted {
                greeted = true
                if let marker, marker.isOn(Date()) {
                    send(LiveProtocol.here(marker, now: Date()))
                }
                checkMarker()
            }
            arrive()
        case .react(let reaction, let count):
            let others = echo.others(reaction, count: count)
            fly(reaction, count: others, own: false)
        case .limit(let retryIn):
            // Our last one was not counted: nothing comes back to skip, and nothing more is sent until then.
            blockedUntil = Date().addingTimeInterval(retryIn)
            echo.clear()
            mine = nil
        case .pong:
            break
        }
    }

    /// A tap on a reaction. It always flies on this device; it is sent at most once a minute.
    func react(_ reaction: Reaction) {
        fly(reaction, count: 1, own: true)
        let now = Date()
        guard !DebugLaunch.live, state != nil, task != nil,
              now.timeIntervalSince(lastSent) >= LiveProtocol.sendGap, now >= blockedUntil else { return }
        lastSent = now
        echo.sent(reaction)
        mine = reaction
        mineUntil = now.addingTimeInterval(LiveProtocol.window)
        send(LiveProtocol.react(reaction))
    }

    // MARK: - "In the queue here"

    /// What the status on the screen says. Called each time it has been fetched.
    func see(_ sight: QueueMarker.Sight) {
        self.sight = sight
        if sight == .closed { lastSeenClosed = Date() }
        checkMarker()
    }

    private func checkMarker() {
        let now = Date()
        guard let marker else { return }
        guard marker.isOn(now) else {
            keep(nil)
            return
        }
        followIfMarked()
        guard greeted || DebugLaunch.live else { return }
        switch marker.check(sight, lastSeenClosed: lastSeenClosed, now: now) {
        case .unchanged:
            break
        case .changed(let next, let tells):
            keep(next)
            if tells { send(LiveProtocol.here(next, now: now)) }
        case .ended(let end):
            keep(nil)
            send(LiveProtocol.notHere(end))
            if end == .open { fly(.apent, count: 1, own: true) }
        }
    }

    private func keep(_ new: QueueMarker?) {
        marker = new
        if new == nil {
            position.unfollow()
            drive = DriveWatch()
            ignoresDriving = false
        }
        guard !DebugLaunch.live else { return }
        if let new, let data = try? JSONEncoder().encode(new) {
            UserDefaults.standard.set(data, forKey: markerKey)
        } else {
            UserDefaults.standard.removeObject(forKey: markerKey)
        }
    }

    /// Turns the mark on or off. The position is only used here, to say "near" or not and whether the phone moves.
    func toggleMarker(lat: Double?, lon: Double?) {
        guard !isMarking else { return }
        if marker != nil {
            keep(nil)
            send(LiveProtocol.notHere())
            return
        }
        guard !DebugLaunch.live, let lat, let lon else {
            mark(near: false)
            return
        }
        isMarking = true
        Task {
            let here = await position.once()
            isMarking = false
            guard wanted else { return }
            var near = false
            if let here, here.horizontalAccuracy >= 0, here.horizontalAccuracy <= Self.nearby {
                near = Geo.distance(lat1: here.coordinate.latitude, lon1: here.coordinate.longitude, lat2: lat, lon2: lon) <= Self.nearby
            }
            if let speed = here?.speed, speed > DriveWatch.drivingSpeed {
                unconfirmed = near
                asksPassenger = true
            } else {
                mark(near: near)
            }
        }
    }

    func confirmPassenger() {
        guard let near = unconfirmed else { return }
        unconfirmed = nil
        ignoresDriving = true
        mark(near: near)
    }

    private func mark(near: Bool) {
        let new = QueueMarker(pressed: Date(), near: near, closed: sight == .closed)
        keep(new)
        // Without a connection it is told when there is one.
        if greeted { send(LiveProtocol.here(new, now: Date())) }
        followIfMarked()
    }

    /// Never asks for the position by itself: only when it is already allowed.
    private func followIfMarked() {
        guard marker != nil, wanted, !ignoresDriving, !DebugLaunch.live else { return }
        position.follow { [weak self] location in
            guard let self, self.marker != nil else { return }
            let fix = DriveWatch.Fix(lat: location.coordinate.latitude, lon: location.coordinate.longitude, at: location.timestamp,
                                     accuracy: location.horizontalAccuracy, speed: location.speed >= 0 ? location.speed : nil)
            guard self.drive.drives(fix) else { return }
            self.keep(nil)
            self.send(LiveProtocol.notHere(.drive))
        }
    }

    // MARK: - Flying emojis

    private func fly(_ reaction: Reaction, count: Int, own: Bool, size: CGFloat? = nil) {
        guard count > 0 else { return }
        let room = Self.maxFlying - flyers.count
        func add(size: CGFloat, count: Int = 1) {
            flyers.append(Flyer(reaction: reaction, own: own, size: size, count: count, drift: Double.random(in: -1...1)))
        }
        if count > 3 || room <= 0 {
            // Many at once become one with the number; a couple past the limit, then none.
            if !own, room > -2 { add(size: 48, count: count) }
            return
        }
        for _ in 0..<min(count, room) {
            add(size: size ?? (own ? 52 : 40))
        }
    }

    /// Once per screen: what the others have pressed the last half hour rises from the buttons, and the counts
    /// count up. Nothing is sent.
    private func arrive() {
        guard !arrived, let summary else { return }
        arrived = true
        let order = LiveProtocol.arrival(summary.counts)
        guard !order.isEmpty, let top = order.first, !UIAccessibility.isReduceMotionEnabled else { return }
        counted = 0
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            self?.feeling = top
            let steps = 30
            var flown = 0
            for step in 1...steps {
                guard let self else { return }
                let part = Double(step) / Double(steps)
                while flown < order.count, Double(flown) / Double(order.count) < part {
                    self.fly(order[flown], count: 1, own: false, size: order[flown] == top ? 56 : nil)
                    flown += 1
                }
                self.counted = 1 - (1 - part) * (1 - part)
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
            self?.feeling = nil
        }
    }

    /// Called by the view when an emoji has finished its flight.
    func landed(_ flyer: Flyer) {
        flyers.removeAll { $0.id == flyer.id }
    }

    // MARK: - Demo (debug builds only): a made-up state, and no connection

    private func startDemo() {
        guard state == nil else { return }
        let now = Date().timeIntervalSince1970 * 1000
        if DebugLaunch.queue { marker = QueueMarker(pressed: Date(), near: true, closed: false) }
        let marks = DebugLaunch.queue ? (1...5).map { now + Double($0) * 600_000 } : []
        let made: [(Reaction, Int)] = [(.frustrert, 7), (.venter, 4), (.lettet, 1)]
        state = LiveState(now: now, watching: 13, recent: made.flatMap { reaction, count in
            (0..<count).map { LiveState.Entry(at: now - Double($0 + 1) * 60_000, reaction: reaction) }
        }, marks: marks, near: Array(marks.prefix(3)))
        arrive()
        mine = .venter
        keepAlive = Task { [weak self] in
            while !Task.isCancelled {
                self?.fly(.frustrert, count: 1, own: false)
                try? await Task.sleep(nanoseconds: 700_000_000)
                self?.fly(.venter, count: 1, own: true)
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
        }
    }
}
