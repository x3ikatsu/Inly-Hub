import QuartzCore

/// Fixed-timestep clock (the accumulator pattern used by game engines).
///
/// Simulation always advances in exact `1/hz` steps, however unevenly frames
/// arrive. Real frame time is fed into an accumulator; each frame runs as many
/// whole steps as have built up (capped, so a stall can't cause a catch-up
/// spiral), and returns `alpha`: how far real time sits between the last two
/// steps. Renderers draw `previous + (current - previous) * alpha`, so motion
/// is smooth between steps instead of snapping.
struct FixedStepClock {
    let step: Double
    private let maxFrame: Double
    private let maxSteps: Int
    private var last: CFTimeInterval?
    private var accumulator: Double = 0
    private(set) var steps: Int = 0

    init(hz: Double = 60, maxFrame: Double = 0.25, maxSteps: Int = 5) {
        step = 1 / hz
        self.maxFrame = maxFrame
        self.maxSteps = maxSteps
    }

    /// Simulation time at the most recent fixed step.
    var simTime: Double { Double(steps) * step }

    /// Time of fixed step number `index` within the steps returned by the
    /// latest `advance` (0 = first of them).
    func time(ofStep index: Int, of count: Int) -> Double {
        simTime - Double(count - 1 - index) * step
    }

    /// Render time: interpolated between the previous and current step.
    func renderTime(alpha: Float) -> Double {
        max(0, simTime - step + Double(alpha) * step)
    }

    /// Feed the current time; returns how many fixed steps to run now and the
    /// interpolation fraction for drawing.
    mutating func advance(now: CFTimeInterval = CACurrentMediaTime()) -> (steps: Int, alpha: Float) {
        guard let last else {
            self.last = now
            steps += 1
            return (1, 1)
        }
        let frame = min(max(now - last, 0), maxFrame)
        self.last = now
        accumulator += frame
        var n = 0
        while accumulator >= step, n < maxSteps {
            accumulator -= step
            n += 1
        }
        if accumulator >= step {
            accumulator = accumulator.truncatingRemainder(dividingBy: step)
        }
        steps += n
        return (n, Float(min(max(accumulator / step, 0), 1)))
    }
}
