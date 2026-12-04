# 0098. The welcome and the setup window move by swipe and by their dots

Status: Accepted (owner, 2026-12-03)

Amends ADR 0057 (the iPhone and iPad welcome, "three steps moved by their buttons"). The steps, Skip and what each step asks for stand.

## Context
The iPhone welcome could go back by a drag from the left or Back, and neither flow let a person jump to a step they had already seen. The page dots were decoration.

## Decision
- **One rule in Core, `StepNavigation`:** a flow knows its current step and the furthest step reached. A jump is allowed only to a step from one to the furthest; going back never lowers the furthest. Continue moves one step on and raises it. A step ahead of the furthest is refused, so the Mac's permission step and the iPhone's choices are never skipped.
- **iPhone and iPad:** a swipe left goes on and a swipe right goes back (`StepSwipe`: at least 80 points and mostly horizontal, so a vertical scroll inside a step never moves it; the directions flip in a right-to-left layout). A tap on a dot jumps to a step already reached; each dot has a 44-point target and the capsules keep their look. Link previews are still switched on only when step two first appears.
- **Mac setup window:** its dots are buttons for the steps already reached, with the link pointer on a step that can be jumped to. `OnboardingProgress.show(_:)` sets the flags that put the step in view; it never creates the key, so a later screen before the key exists changes nothing.
- **VoiceOver, both:** the dots are one adjustable element with the value "Step 2 of 3"; increment and decrement stay inside the reached steps.
- **Not done on the Mac:** a two-finger swipe. SwiftUI on macOS 15 has no trackpad swipe gesture, and an `NSEvent` scroll monitor would conflict with the window's own scrolling. The arrow keys, Back and the dots remain.
- At accessibility text sizes the iPhone's dots stay hidden, as before; Back and Continue are the way through.

## Consequences
- The progress dots are controls now, so a UI test must not assume they are decoration.
- Tested: `StepNavigationTests`, `OnboardingProgressTests`, `MobileWelcomeTests`, `WelcomeUITests`, `OnboardingAndStatesTests`.

## Docs affected
- `decisions/README.md`, `docs/guide/getting-started.md`, `docs/design/ios-library.md`
