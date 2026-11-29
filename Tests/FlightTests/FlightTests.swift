import CoreGraphics
import Testing
@testable import Flight

@Test func springVectorSettlesOnItsTarget() {
    var spring = SpringVector(values: [0, 10], tolerances: [0.01, 0.01], spring: .transition)
    spring.retarget([100, -20])
    var time = 0.0
    while !spring.step(1.0 / 120) { time += 1.0 / 120; #expect(time < 3) }
    #expect(spring.values == [100, -20])
}

@Test func retargetingKeepsVelocity() {
    var spring = SpringVector(values: [0], tolerances: [0.01], spring: .transition)
    spring.retarget([100])
    for _ in 0..<10 { _ = spring.step(1.0 / 120) }
    let moving = spring.velocities[0]
    #expect(moving > 0)
    spring.retarget([0])
    #expect(spring.velocities[0] == moving)
    _ = spring.step(1.0 / 120)
    // Still going out for a moment: turned, not stopped.
    #expect(spring.velocities[0] > 0)
}

#if canImport(UIKit)
import UIKit

@Test func placeRoundTripsThroughItsVector() {
    let place = FlightPlace(frame: CGRect(x: 10, y: 20, width: 30, height: 40), turn: 0.1, corner: 6, extras: [0.5])
    #expect(FlightPlace(place.vector) == place)
    #expect(place.frame == CGRect(x: 10, y: 20, width: 30, height: 40))
}

@MainActor @Test func aPieceWithItsTargetLostVanishesWhereItWasGoing() {
    var target: FlightPlace? = FlightPlace(frame: CGRect(x: 200, y: 400, width: 100, height: 100), extras: [1])
    var shown: FlightPlace?
    let piece = FlightPiece(from: FlightPlace(frame: CGRect(x: 0, y: 0, width: 300, height: 300), extras: [0]), target: { target }) {
        shown = $0
    }
    let group = FlightGroup(pieces: [piece])
    var landed = false
    group.onLanded = { landed = true }
    group.start()
    for _ in 0..<6 { group.step(1.0 / 120) }
    target = nil
    var frames = 0
    while !landed { group.step(1.0 / 120); frames += 1; #expect(frames < 600) }
    #expect(shown?.opacity == 0)
    #expect(shown?.center == CGPoint(x: 250, y: 450))
    #expect(abs((shown?.size.width ?? 0) - 86) < 0.5)
    #expect(shown?.extras == [1])
}

@MainActor @Test func aPieceToldToKeepGoingWhenLostLandsWhereItWasGoing() {
    var target: FlightPlace? = FlightPlace(frame: CGRect(x: 200, y: 400, width: 100, height: 100))
    var shown: FlightPlace?
    let piece = FlightPiece(from: FlightPlace(frame: CGRect(x: 0, y: 0, width: 300, height: 300)), target: { target }) { shown = $0 }
    piece.lost = nil
    let group = FlightGroup(pieces: [piece])
    var landed = false
    group.onLanded = { landed = true }
    group.start()
    target = nil
    var frames = 0
    while !landed { group.step(1.0 / 120); frames += 1; #expect(frames < 600) }
    #expect(shown?.opacity == 1)
    #expect(shown?.frame == CGRect(x: 200, y: 400, width: 100, height: 100))
}

@MainActor @Test func aPieceFollowsAMovingTargetAndLandsOnIt() {
    var target = FlightPlace(frame: CGRect(x: 200, y: 400, width: 80, height: 80))
    var shown: FlightPlace?
    let piece = FlightPiece(from: FlightPlace(frame: CGRect(x: 0, y: 0, width: 300, height: 300)), target: { target }) { shown = $0 }
    let group = FlightGroup(pieces: [piece])
    var landed = false
    group.onLanded = { landed = true }
    group.start()
    // Drive it by hand: the content scrolls 5 points a frame while it flies.
    for _ in 0..<240 where !landed {
        target.center.y -= 5
        group.step(1.0 / 120)
    }
    #expect(landed)
    #expect(shown?.frame == target.frame)
    group.stop()
}

@MainActor @Test func aPieceSetsOffAtTheFingersSpeed() {
    let piece = FlightPiece(from: FlightPlace(frame: CGRect(x: 0, y: 0, width: 10, height: 10)), velocity: CGPoint(x: 900, y: 0), target: { nil }) { _ in }
    // No target yet: it coasts on its speed.
    let group = FlightGroup(pieces: [piece])
    group.step(1.0 / 120)
    #expect(piece.place.center.x > 5)
}

@Test func placesMix() {
    let a = FlightPlace(frame: CGRect(x: 0, y: 0, width: 10, height: 10), corner: 2, extras: [0])
    let b = FlightPlace(frame: CGRect(x: 100, y: 0, width: 30, height: 10), corner: 6, extras: [1])
    let m = a.mixed(with: b, 0.5)
    #expect(m.size.width == 20 && m.corner == 4 && m.extras == [0.5])
}

@MainActor @Test func aPieceIgnoresTouches() {
    let view = UIView()
    _ = FlightPiece(view: view, from: FlightPlace(frame: .zero), target: { nil })
    #expect(!view.isUserInteractionEnabled)
}

/// Laid out afresh as it flies, a part pinned to its trailing edge goes with it frame by frame.
@MainActor @Test func aPieceThatLaysOutMovesItsParts() {
    let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
    let part = UIView()
    part.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(part)
    NSLayoutConstraint.activate([
        part.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        part.topAnchor.constraint(equalTo: view.topAnchor),
        part.widthAnchor.constraint(equalToConstant: 10),
        part.heightAnchor.constraint(equalToConstant: 10),
    ])
    view.layoutIfNeeded()
    let target = FlightPlace(frame: CGRect(x: 0, y: 0, width: 300, height: 40))
    let piece = FlightPiece(view: view, from: FlightPlace(frame: view.frame), target: { target }, laysOut: true)
    let group = FlightGroup(pieces: [piece])
    group.start()
    group.step(1.0 / 120)
    // Mid-way: wider, the part at its edge (layout rounds to pixels).
    #expect(view.bounds.width > 100)
    #expect(abs(part.frame.maxX - view.bounds.width) < 1)
    for _ in 0..<240 { group.step(1.0 / 120) }
    #expect(part.frame.maxX == 300)
    group.stop()
}

/// The shadow's drawn blurs hold the shadow: some of their pixels are seen (on every platform,
/// the Mac's included, whatever its drawing context's scale).
@MainActor @Test func elevationShadowSpritesAreDrawn() throws {
    let shadow = ElevationShadow(image: nil, shape: CGSize(width: 200, height: 260), corner: 18, rest: 4,
                                 full: CGSize(width: 800, height: 1000), dark: false)
    for layer in shadow.layers {
        let sprite = try #require(layer.contents as! CGImage?)
        var px = [UInt8](repeating: 0, count: sprite.width * sprite.height * 4)
        let drawn = px.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: sprite.width, height: sprite.height, bitsPerComponent: 8,
                      bytesPerRow: sprite.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                .map { $0.draw(sprite, in: CGRect(x: 0, y: 0, width: sprite.width, height: sprite.height)); return true } ?? false
        }
        #expect(drawn)
        let alphas = stride(from: 3, to: px.count, by: 4).map { px[$0] }
        // The middle of the shape is fully shadowed; its edge soft.
        #expect(alphas.max() ?? 0 > 200, "sprite \(sprite.width)×\(sprite.height) is empty")
    }
}
#endif
