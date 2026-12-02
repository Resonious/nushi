# 0153. Every press shows something

Status: accepted, 2026-12-02. Builds on [0049](0049-controls-look-like-controls.md) (one set of controls, each on `Pressable`).

## Context
The owner pressed Clean up… in the pull request widget and saw nothing while it worked, and asked that every press either does something visible or shows a loading state. An audit found about 45 presses where nothing changes until a slow call ends, about 30 not safe against a second press and 8 that drop their error. One cause: every control took a `VoidCallback`, so a handler's Future was dropped and no control knew its press still ran.

## Decision
- **Within `Waits.loading` of a press the user sees**, in this order of preference: its effect (it opens at once: Clean up… opens from its row's item, with no read first); the control working; a toast where no control is left to show it (a menu's pick, a key: these follow). A second press while one runs does nothing, and an error is shown. Busy means working, never asking: nothing is busy behind a dialog its handler opened.
- **The controls take what the handler returns**: `Pressable.onTap`, `Button.onPressed` and the other controls' are `FutureOr<void> Function()?`. A closure held in a `VoidCallback` three widgets up still returns its Future when called, so every async handler gets this with no change where it's written.
- **A press that returns a Future** is running until it ends: presses (pointer, Enter, Space) are ignored, the control stays enabled and focused (a disabled one would drop the focus onto a dialog's Cancel), its pressed tint stays (`ControlLook.running`) and past `Waits.loading` it is busy (`ControlLook.busy`), both drawn only while its route is the top one, so nothing looks pressed or busy behind a dialog its own call opened; an uncaught error is `tryOrShow`'s toast. A screen reader hears its value as Busy (Flutter's semantics have no busy flag). A handler that returns nothing costs what it did: no timer, no rebuild.
- **One press by key**: `guard:` keeps the run in the window's `Running` (`RunningHost`, beside the toasts), so an action's several controls are one press and a row a lazy list builds anew keeps it; without a key the guard is the control's own.
- **The busy look**: the label, icon, hint and ▾ laid out as ever and unseen, the app's `Spinner` in the label's ink centred in their place, so nothing sits over anything, the size never changes, and it reads on an accent or red fill. A `Pressable` that draws itself is at half strength while busy unless it draws busy itself (`ownBusy`). `RunButton` keeps its words, which change at once; its call is its runner's, so no spinner doubles them.

## Consequences
- Every async handler in the app now has a guard and an error toast; a control whose call opened a dialog looks at rest behind it, and pressed (busy past the wait) again if the call goes on once it closes.
- A handler whose Future never ends would keep its control running: the Future a press returns must end. One that waits on the user outside a route (the system's file panel: Add project…, Open a folder…, Choose image…) drops its Future, since that is asking, not working.
- The other controls draw busy the same way: `PillButton`, `RoundButton`, `SplitButton`'s action, `LinkText` (the spinner at its text's start), `IconTap` (not `.working`, whose spinner is its own), the phone's `PhoneButton`, `PhoneIcon` and `PhoneLink`; a `Tap` row keeps its tint and draws no spinner, as what it opens shows. The gallery's busy sheet holds them all.
- To follow: menus, ⌘K, the menu bar and keys through one `runAction` (a toast past `Waits.slow`); Stop, the mode and model pills and the phone's sheet shown by their effect; the dropped errors; a lint for a Future hidden from a press (`unawaited(` in a press argument).

## Alternatives considered
- **A separate `run:` beside `onPressed`**: it misses a Future passed through a `VoidCallback` field, the owner's own case.
- **Disabled while running**: the keyboard's focus leaves the control.
- **A spinner over the dimmed label, or an icon slot that appears**: two things over each other, unreadable in a small pill, and a width that changes.
- **A guard per control only**: lost when a list recycles the row, and not shared by an action's several controls.
