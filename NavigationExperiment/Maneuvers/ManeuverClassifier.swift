import Foundation
import NavPlanning

public enum ManeuverClassifier {
    public static func classify(_ step: RouteStep) -> Maneuver {
        let original = step.instruction
        let text = original.trimmingCharacters(in: .whitespacesAndNewlines)

        func matches(_ pattern: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }

        func result(_ kind: TurnKind, extractRoad: Bool = false) -> Maneuver {
            var road: String?
            if extractRoad,
               let expression = try? NSRegularExpression(
                    pattern: #"\b(?:onto|on(?!\s+(?:the\s+)?(?:left|right)\b))\s+(.+?)\s*$"#,
                    options: [.caseInsensitive]),
               let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                let value = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { road = value }
            }
            return Maneuver(kind: kind, road: road, instruction: original)
        }

        // Match the instruction's action before looking for directional words in road names.
        if matches(#"^(?:you (?:have |have now |are )?(?:arrived|reached)|you(?:'ve|’ve) arrived|arrive(?:d)? at\s+\S+|(?:your |the )?destination (?:is|will be) (?:on|ahead))\b"#) {
            return result(.arrive)
        }
        if matches(#"^(?:at (?:the |the next )?roundabout\b|(?:enter|take|continue (?:through|around)) (?:the |a )?roundabout\b|take (?:the )?(?:first|second|third|fourth|\d+(?:st|nd|rd|th)) exit (?:at|in|from) (?:the )?roundabout\b)"#) {
            return result(.roundabout)
        }
        if matches(#"^(?:make (?:a |an )?|take (?:a |an )?|perform (?:a |an )?|make a legal )?u[ -]?turn\b"#) {
            return result(.uTurn, extractRoad: true)
        }
        if matches(#"^(?:take|use|keep (?:to )?(?:the )?(?:left|right) (?:at|for))\b.*\b(?:exit|ramp)\b.*\b(?:on (?:the )?left|left (?:exit|ramp))\b|^(?:take|use) (?:the |a )?left (?:exit|ramp)\b|^(?:take|use) (?:the |a )?(?:exit|ramp) left\b|^(?:take|use) (?:exit|the exit|the ramp|a ramp)\b.*\b(?:on|to) (?:the )?left\b"#) {
            return result(.exitLeft, extractRoad: true)
        }
        if matches(#"^(?:take|use) (?:the |a )?right (?:exit|ramp)\b|^(?:take|use) (?:the |a )?(?:exit|ramp) right\b|^(?:take|use) (?:exit|the exit|the ramp|a ramp)\b.*\b(?:on|to) (?:the )?right\b"#) {
            return result(.exitRight, extractRoad: true)
        }
        if matches(#"^(?:turn|make (?:a |an )?)?\s*sharp(?:ly)? (?:left|left turn)\b"#) {
            return result(.sharpLeft, extractRoad: true)
        }
        if matches(#"^(?:turn|make (?:a |an )?)?\s*sharp(?:ly)? (?:right|right turn)\b"#) {
            return result(.sharpRight, extractRoad: true)
        }
        if matches(#"^(?:turn )?slight(?:ly)? left\b|^keep (?:to (?:the )?)?left\b|^bear left\b"#) {
            return result(.slightLeft, extractRoad: true)
        }
        if matches(#"^(?:turn )?slight(?:ly)? right\b|^keep (?:to (?:the )?)?right\b|^bear right\b"#) {
            return result(.slightRight, extractRoad: true)
        }
        if matches(#"^(?:turn (?:left)|make (?:a )?left(?: turn)?)\b"#) {
            return result(.left, extractRoad: true)
        }
        if matches(#"^(?:turn (?:right)|make (?:a )?right(?: turn)?)\b"#) {
            return result(.right, extractRoad: true)
        }
        if matches(#"^(?:continue (?:straight|on|along)|continue$|go straight|head straight|keep straight)\b"#) {
            return result(.straight, extractRoad: true)
        }
        return result(.unknown)
    }
}
