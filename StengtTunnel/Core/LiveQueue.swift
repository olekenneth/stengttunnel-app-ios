//
//  LiveQueue.swift
//  Stengt tunnel
//
//  "In the queue here": the rules for the mark, as on the website. It lasts
//  an hour, is renewed while the tunnel is closed, and goes by itself when the
//  tunnel opens or the phone drives off. Only the mark itself is kept, on this
//  device; positions are never kept or sent.
//

import Foundation

struct QueueMarker: Codable, Equatable {
    static let duration: TimeInterval = 60 * 60
    /// Renewed when less than this is left, but never past `longest` after the press.
    static let renewUnder: TimeInterval = 30 * 60
    static let longest: TimeInterval = 6 * 60 * 60
    /// Seen closed this recently, an opening was seen as it happened.
    static let openSeen: TimeInterval = 3 * 60

    var until: Date
    /// When it was pressed.
    var since: Date
    /// The tunnel has been seen closed while the mark was on.
    var sawClosed: Bool
    /// The phone was near the tunnel when it was pressed.
    var near: Bool

    /// What the status says about the tunnel. Old data and everything in between is unclear.
    enum Sight {
        case closed, open, unclear
    }

    enum End: String {
        /// Seen opening.
        case open
        /// Found open after having been away.
        case late
        /// The phone drives.
        case drive
    }

    enum Outcome: Equatable {
        case unchanged
        /// Keep this instead; `send` when the service must know.
        case changed(QueueMarker, send: Bool)
        case ended(End)
    }

    init(pressed now: Date, near: Bool, closed: Bool) {
        until = now.addingTimeInterval(Self.duration)
        since = now
        sawClosed = closed
        self.near = near
    }

    func isOn(_ now: Date) -> Bool { until > now }

    func check(_ sight: Sight, lastSeenClosed: Date?, now: Date) -> Outcome {
        switch sight {
        case .closed:
            let renewed = min(now.addingTimeInterval(Self.duration), since.addingTimeInterval(Self.longest))
            let renew = until.timeIntervalSince(now) < Self.renewUnder && renewed > until.addingTimeInterval(60)
            guard renew || !sawClosed else { return .unchanged }
            var next = self
            next.sawClosed = true
            if renew { next.until = renewed }
            return .changed(next, send: renew)
        case .open where sawClosed:
            let seen = lastSeenClosed.map { now.timeIntervalSince($0) <= Self.openSeen } ?? false
            return .ended(seen ? .open : .late)
        default:
            return .unchanged
        }
    }
}

/// Has the phone driven off? Two positions in a row that move faster than 20 km/h, or that are more than a
/// kilometre from the first.
struct DriveWatch {
    static let drivingSpeed = 20 / 3.6
    private static let worstAccuracy = 100.0
    private static let shortest = 100.0
    private static let far = 1000.0

    struct Fix {
        var lat: Double
        var lon: Double
        var at: Date
        /// Metres; negative when the position is not valid.
        var accuracy: Double
        /// Metres per second, nil when not known.
        var speed: Double?
    }

    private var anchor: Fix?
    private var previous: Fix?
    private var moving = 0
    private var away = 0

    mutating func drives(_ fix: Fix) -> Bool {
        guard fix.accuracy >= 0, fix.accuracy <= Self.worstAccuracy else { return false }
        var moves = (fix.speed ?? 0) >= Self.drivingSpeed
        if let previous {
            let seconds = fix.at.timeIntervalSince(previous.at)
            guard seconds >= 2 else { return false }
            let metres = Geo.distance(lat1: previous.lat, lon1: previous.lon, lat2: fix.lat, lon2: fix.lon)
            if metres >= Self.shortest, metres / seconds >= Self.drivingSpeed { moves = true }
        }
        let first = anchor ?? fix
        anchor = first
        previous = fix
        moving = moves ? moving + 1 : 0
        away = Geo.distance(lat1: first.lat, lon1: first.lon, lat2: fix.lat, lon2: fix.lon) > Self.far ? away + 1 : 0
        return moving >= 2 || away >= 2
    }
}

/// The cars on the edge of the card: a picture of how many are there, never a number.
enum QueuePicture {
    static let maxCars = 10
    /// People in the apps per person in the picture.
    static let appUsersPerPerson = 2

    /// None under three, one each up to four, then slower and slower.
    static func cars(for people: Int) -> Int {
        guard people >= LiveProtocol.minShown else { return 0 }
        let count = people <= 4 ? people : 4 + Int((2.5 * log2(Double(people) / 4)).rounded())
        return min(count, maxCars)
    }
}

/// Cars on a road that ends in a tunnel. When the tunnel is open they drive through it, and otherwise they stand
/// in front of it. Each car follows the one ahead, so none drives into another whatever changes.
struct QueueRoad {
    static let carWidth = 30.0
    static let portalWidth = 44.0
    /// From the portal to the end of the road.
    static let portalInset = 16.0
    private static let entry = -32.0
    /// Seconds through the picture.
    private static let lap = 7.0

    struct Car: Equatable {
        /// Which of the drawn vehicles.
        var style: Int
        var x: Double
        var own = false
        /// On its way into the tunnel.
        fileprivate(set) var leaving = false
        fileprivate var age = 0.0
        /// Seconds since it began to fade away where it stands.
        fileprivate var fading: Double?
    }

    /// Front first.
    private(set) var cars: [Car] = []
    private(set) var ownCar: Car?
    private var width = 0.0
    private var wanted = 0
    private var flows = true
    private var wantsOwn = false
    private var made = 0

    var isEmpty: Bool { cars.isEmpty && ownCar == nil && wanted == 0 && !wantsOwn }

    private var road: Double { width - Self.portalInset }
    private var gone: Double { road - Self.portalWidth / 2 - Self.carWidth / 2 }
    private var speed: Double { max(20, (gone - Self.entry) / Self.lap) }
    private var front: Double { road - Self.portalWidth - 10 }
    var spacing: Double { min(Self.carWidth + 6, max(12, (front - 18) / Double(QueuePicture.maxCars))) }

    private func place(_ index: Int) -> Double { front - Double(index + 1) * spacing }

    /// - Parameters:
    ///   - count: the cars in the picture, the visitor's own included.
    ///   - flows: the tunnel is open and nobody says they stand in a queue.
    mutating func set(width: Double, count: Int, flows: Bool, own: Bool) {
        let first = self.width == 0
        let stops = self.flows && !flows
        self.width = width
        self.flows = flows
        wantsOwn = own
        wanted = max(0, min(count, QueuePicture.maxCars) - (own ? 1 : 0))
        if first {
            settle()
            return
        }
        if !own, var car = ownCar {
            car.leaving = true
            ownCar = nil
            cars.insert(car, at: cars.firstIndex { $0.x < car.x } ?? cars.endIndex)
        }
        guard !flows else { return }
        if stops {
            // Past the first place: these drive on.
            for index in cars.indices where cars[index].x > place(own ? 1 : 0) + 2 { cars[index].leaving = true }
        }
        var extra = cars.filter { !$0.leaving && $0.fading == nil }.count - wanted
        while extra > 0 {
            if own {
                // The own car stands in the way of the others, so the last one goes.
                if let last = cars.lastIndex(where: { !$0.leaving && $0.fading == nil }) { cars[last].fading = 0 }
            } else if let next = cars.firstIndex(where: { !$0.leaving && $0.fading == nil }) {
                cars[next].leaving = true
            }
            extra -= 1
        }
    }

    /// Everything in its place at once: the first picture, and with reduced motion every picture.
    mutating func settle() {
        cars = (0..<wanted).map { index in
            let x = flows ? gone - (Double(index) + 0.5) * (gone - 4) / Double(wanted) : place(index + (wantsOwn ? 1 : 0))
            return newCar(at: x)
        }
        ownCar = wantsOwn ? Car(style: 0, x: place(0), own: true) : nil
    }

    private mutating func newCar(at x: Double) -> Car {
        made += 1
        return Car(style: made - 1, x: x)
    }

    mutating func step(_ seconds: Double) {
        guard width > 0 else { return }
        let time = min(max(seconds, 0), 0.1)
        var ahead = Double.infinity
        var index = ownCar == nil && !wantsOwn ? 0 : 1
        for i in cars.indices {
            cars[i].age += time
            cars[i].fading = cars[i].fading.map { $0 + time }
            var x = cars[i].x
            if cars[i].leaving {
                x += speed * 1.5 * time
            } else if flows {
                x = max(x, min(x + speed * time, ahead - spacing))
            } else {
                let goal = place(index)
                if x < goal {
                    let pace = min(speed, max(12, (goal - x) * 1.6))
                    x = max(x, min(goal, x + pace * time, ahead - spacing))
                } else {
                    // Makes room for the visitor's own car.
                    x = max(goal, x - 60 * time)
                }
                index += 1
            }
            cars[i].x = x
            ahead = x
        }
        let end = gone
        cars.removeAll { $0.x >= end || ($0.fading ?? 0) > 0.5 }

        let staying = cars.filter { !$0.leaving && $0.fading == nil }.count
        let apart = flows ? max(spacing, (gone - Self.entry) / Double(max(wanted, 1))) : spacing
        if staying < wanted, (cars.last?.x ?? .infinity) - Self.entry >= apart {
            cars.append(newCar(at: Self.entry))
        }

        ownCar?.age += time
        // The own car shows when its place is free, and the cars that drive on have passed it.
        let mine = place(0), room = spacing - 1
        if wantsOwn, ownCar == nil, !cars.contains(where: { $0.leaving ? $0.x < mine + room : abs($0.x - mine) < room }) {
            ownCar = Car(style: 0, x: mine, own: true)
        }
    }

    /// Cars come out of nothing at the left and go into the dark of the tunnel.
    func opacity(_ car: Car) -> Double {
        let edges = min((car.x - Self.entry) / 24, (gone - car.x) / 12)
        let fade = min(car.age / 0.5, 1 - (car.fading ?? 0) / 0.5)
        return max(0, min(1, edges, fade))
    }
}
