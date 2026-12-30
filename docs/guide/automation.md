[← Pesto user guide](README.md)

# Automation

Drive Pesto from scripts, Alfred, Keyboard Maestro, Shortcuts and the shell. Everything here runs locally and sends no data anywhere.

## `pesto://` links
| Link | Does |
|---|---|
| `pesto://open` | Opens the shelf |
| `pesto://list` | Toggles the floating window |
| `pesto://search?q=text` | Opens the shelf with that search |
| `pesto://summary?id=<id>` | Opens the shelf filtered to that clip |
| `pesto://paste?id=<id>` | Pastes the clip |
| `pesto://pin?id=<id>` | Pins or unpins the clip |
| `pesto://collection?name=Work` | Switches to a collection (`pinboard?name=` still works, deprecated) |
| `pesto://clip/<id>` | Copies an eligible clip (`…/show` reveals it on the shelf, `…/open` opens a link in your browser). Secrets, adult clips, pending checks and expiring clips open the shelf instead |
| `pesto://clear?range=hour` | Clears `hour`, `today` or `all` (range required; always asks to confirm) |

Test from Terminal: `open "pesto://search?q=invoice"`. Links never invoke AI.

## Services menu
Select text in any app and choose *Services → Copy to Pesto* (from the app menu or a right-click) to copy and record it.

## AppleScript
```applescript
tell application "Pesto"
    copy item "hello from a script"
    copy item "a secret" concealed true
    get last item
    search history with query "invoice"
    paste item id "UUID"
    list collections
    clear history range "hour"
end tell
```

`search history` and `list collections` return AppleScript lists (one string per item). `clear history` asks to confirm. `concealed true` keeps a copy on this Mac, off Universal Clipboard and out of Pesto and other clipboard managers.

## The `pesto` command
Build the CLI from source with `make build-cli` (it is not bundled in the app download yet):

```bash
pesto copy "some text"                   # copies text so Pesto captures it
echo "a secret" | pesto copy             # reads from stdin (keeps text out of process lists)
echo "a secret" | pesto copy --concealed # host-only and concealed; Pesto does not keep it
pesto last                               # prints the latest non-secret clip (blank while locked)
pesto last --json                        # same output as JSON
pesto install                            # symlinks into /usr/local/bin or ~/.local/bin
```

## Shortcuts (Apple's app)
On Mac, Pesto exposes five actions in Shortcuts and Spotlight:
- **Open Pesto** and **Search Pesto** (opens the shelf pre-filled with a query)
- **Copy from Pesto** (copies the top matching clip for ⌘V)
- **Copy Text to Pesto** (includes a *Concealed* toggle to keep text local and out of history)
- **Hide Clip Contents** (covers or uncovers the shelf; also works as a Focus filter in *System Settings → Focus*)

Assign keyboard shortcuts to any action in Shortcuts. While History Lock is on, actions cannot read or paste clips.

On iPhone and iPad, Pesto adds **Add Clipboard to Pesto**, **Add to Pesto** and **Search Pesto**. **Add Clipboard to Pesto** brings Pesto briefly to the front to read and save the clipboard (iOS blocks background reads). Set *Settings app → Apps → Pesto → Paste from Other Apps* to **Allow** to skip confirmation banners. Nothing saves while History Lock is on. Trigger it hands-free via:
- **Back Tap:** *Settings app → Accessibility → Touch → Back Tap* → choose **Add Clipboard to Pesto**.
- **Action Button** (iPhone 15 Pro and later): *Settings app → Action Button → Shortcut* → choose **Add Clipboard to Pesto**.
- **Shortcuts Automation:** run **Add Clipboard to Pesto** when another app closes.

## Control Center
- **macOS 26 and later:** add **Open Pesto** via *Control Center → Edit Controls*. It carries no clip data and simply opens `pesto://open`.
- **iPhone and iPad:** add **Open Pesto** (opens `pesto://open`) or **Add Clipboard to Pesto** (opens Pesto and saves the clipboard).

## Recent Clips widget (Mac)
Signed releases with the widget extension include a **Recent Clips** widget for the desktop and Notification Center in three sizes. Edit the widget to show **Recent**, **Pinned** or a **Collection** (from your first 24 collections: manual order for plain collections, newest matches for smart ones). Secrets, pending checks, adult clips and expiring clips never appear. Deleted collections prompt "Choose a collection"; renames update live. Choosing a tile copies the clip, reveals it in Pesto or opens a link according to **When a Clip Is Chosen**.

---

[← Settings](settings.md) · [User guide](README.md) · [Privacy and security →](privacy-and-security.md)
