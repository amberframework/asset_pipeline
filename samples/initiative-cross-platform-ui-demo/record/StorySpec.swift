import Foundation

@main enum StorySpec {
    static func main() {
        precondition(Story.beat(at: -Double.leastNonzeroMagnitude) == nil)
        precondition(Story.beat(at: .nan) == nil)
        precondition(Story.beat(at: .infinity) == nil)
        precondition(Story.beat(at: Story.duration) == nil)
        precondition((25...35).contains(Story.duration))
        for (index, beat) in Story.beats.enumerated() {
            let start = Double(index) * Story.seconds
            precondition(Story.beat(at: start.nextDown) == (index == 0 ? nil : Story.beats[index - 1]))
            precondition(Story.beat(at: start) == beat)
            precondition(Story.beat(at: start.nextUp) == beat)
            precondition(Story.beat(at: (start + Story.seconds).nextDown) == beat)
            precondition(beat.dark == (start >= 15) && !beat.caption.isEmpty)
        }
        print("Six beats, appearance change, endpoints and invalid times passed")
    }
}
