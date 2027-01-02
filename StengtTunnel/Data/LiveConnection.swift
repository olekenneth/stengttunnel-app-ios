//
//  LiveConnection.swift
//  Stengt tunnel
//
//  The connection to the live service for one tunnel, while its screen is
//  open: who else is watching, and reactions as they happen.
//
//  The service has a small daily budget shared with the website, so the
//  rules are strict: connect only from the tunnel's own screen, give up after
//  a few attempts, and never try again when the service says "not now".
//

import Foundation
import SwiftUI

/// One emoji on its way up the screen.
struct Flyer: Identifiable, Equatable {
    let id = UUID()
    let reaction: Reaction
    /// Our own are a little bigger.
    let own: Bool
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

    let slug: String

    /// Nil until the service has answered; the card is hidden until then.
    @Published private(set) var state: LiveState?
    @Published private(set) var flyers: [Flyer] = []
    /// Our own last reaction that was sent, while it counts.
    @Published private(set) var mine: Reaction?
    /// Moves every 15 seconds, so old reactions drop out of the counts.
    @Published private(set) var tick = Date()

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

    init(slug: String) {
        self.slug = slug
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
        guard loop == nil, !givenUp else { return }
        loop = Task { [weak self] in
            await self?.run()
        }
        keepAlive = Task { [weak self] in
            var seconds = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                seconds += 15
                self.tick = Date()
                if self.mine != nil, Date() > self.mineUntil {
                    self.mine = nil
                }
                if seconds >= LiveProtocol.pingInterval {
                    seconds = 0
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
                giveUp()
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

    /// The card goes away, and nothing more is tried while this screen is open.
    private func giveUp() {
        givenUp = true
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
        guard let message = LiveProtocol.parse(text) else { return }
        switch message {
        case .state(let new):
            attempts = 0
            offset = new.now - Date().timeIntervalSince1970 * 1000
            tick = Date()
            state = new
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

    // MARK: - Flying emojis

    private func fly(_ reaction: Reaction, count: Int, own: Bool) {
        guard count > 0 else { return }
        let room = Self.maxFlying - flyers.count
        for _ in 0..<min(count, max(0, room), 6) {
            flyers.append(Flyer(reaction: reaction, own: own, drift: Double.random(in: -1...1)))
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
        let made: [(Reaction, Int)] = [(.frustrert, 7), (.venter, 4), (.lettet, 1)]
        state = LiveState(now: now, watching: 13, recent: made.flatMap { reaction, count in
            (0..<count).map { LiveState.Entry(at: now - Double($0 + 1) * 60_000, reaction: reaction) }
        })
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
