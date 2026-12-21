import Combine
import Foundation

private actor SamplingWorker {
    private var sampler: MetricSampler?
    private var lastRead: ContinuousClock.Instant?

    func read(at now: ContinuousClock.Instant, includeApplications: Bool) -> (sample: MonitorSample, reset: Bool) {
        let reset = lastRead.map { $0.duration(to: now) > .seconds(3) } ?? true
        if reset { sampler = nil }
        let activeSampler = sampler ?? MetricSampler()
        sampler = activeSampler
        lastRead = now
        return (activeSampler.sample(includeApplications: includeApplications), reset)
    }
}

@MainActor
final class MonitorStore: ObservableObject {
    @Published private(set) var history: [MonitorSample] = []
    var sample: MonitorSample? { history.last }

    private let worker = SamplingWorker()
    private var updateTask: Task<Void, Never>?
    private var includeApplications = false

    func setDashboardVisible(_ visible: Bool) {
        guard visible != includeApplications else { return }
        includeApplications = visible
        guard visible, updateTask != nil else { return }
        Task { [weak self, worker] in
            let reading = await worker.read(at: ContinuousClock.now, includeApplications: true)
            self?.publish(reading.sample, reset: reading.reset)
        }
    }

    func start() {
        guard updateTask == nil else { return }
        updateTask = Task { [weak self, worker] in
            let clock = ContinuousClock()
            var deadline = clock.now
            while !Task.isCancelled {
                let reading = await worker.read(
                    at: clock.now,
                    includeApplications: self?.includeApplications ?? false
                )
                guard !Task.isCancelled else { return }
                self?.publish(reading.sample, reset: reading.reset)
                deadline += .seconds(1)
                if deadline <= clock.now { deadline = clock.now + .seconds(1) }
                do {
                    try await clock.sleep(until: deadline, tolerance: .milliseconds(40))
                } catch {
                    return
                }
            }
        }
    }

    private func publish(_ reading: MonitorSample, reset: Bool) {
        let previous = reset ? [] : history.filter {
            let age = reading.timestamp.timeIntervalSince($0.timestamp)
            return age >= 0 && age < 60
        }
        history = Array(previous.suffix(60)) + [reading]
    }

    func stop() {
        updateTask?.cancel()
        updateTask = nil
    }
}
