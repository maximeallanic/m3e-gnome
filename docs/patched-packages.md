# What needs a patched GTK, libadwaita, Shell or Mutter

The theme in this repository is style sheets, a palette engine and icons. It installs and runs on **stock** GNOME 51 with
none of the author's patched packages, and that is the setup this repository documents and tests. Part of what the
author's own desktop shows cannot be done with CSS: it needs a change in the toolkit or in the compositor. Those changes
live in forks, one branch per Debian version:

| Package | Fork | Branch |
|---|---|---|
| GTK 4 | <https://github.com/maximeallanic/gtk> | `m3e/4.24.1+ds-1` |
| libadwaita | <https://github.com/maximeallanic/libadwaita> | `m3e/1.10.0-2` |
| GNOME Shell | <https://github.com/maximeallanic/gnome-shell> | `m3e/51.0-3` |
| Mutter | <https://github.com/maximeallanic/mutter> | `m3e/51.0-3` |
| GJS | <https://github.com/maximeallanic/gjs> | `m3e/1.90.1-1` |

The branch name is the Debian version it applies to (checked on 2026-12-06).

Each branch carries its patches as commits on the matching upstream tag, with a README at the top that says what the
branch holds and why it is not upstream. Some of the patches are also sent upstream as merge requests; the branch README
links them. This repository does **not** install them: replacing the GTK, Mutter or Shell of a distribution is a decision
for the owner of the machine, and a package built from the branch is a package you maintain.

Everything below is what you get on stock, and what a patched package adds. "Stock" means the sheet still applies and the
widget still works; it only lacks the listed behaviour.

## GTK 4 and libadwaita

| What | On stock GNOME 51 | With the patched package |
|---|---|---|
| Switch (`GtkSwitch`) | The handle moves with GTK's own transition and the state changes at the end | The handle slides like Material's, and the value changes at the start of the movement |
| Notebook tabs, `GtkStackSwitcher`, `AdwViewSwitcher` | The active tab indicator jumps to the new tab | One indicator slides between tabs |
| Popovers | Closing hides at once | The popover fades out before it hides |
| `GtkStack`, `AdwNavigationView`, `AdwViewStack`, `AdwTabView` | The transition the application chose (none, or a cross-fade) | A fade-through or shared axis when none was chosen |
| Spinner | The stock arc | The Material loading indicator (seven shapes). The theme leaves its own spinner rules out of the build, so a patched GTK needs the matching setting; see the branch README |
| Read-only entries | GTK marks only the inner text: the rule that removes the editing cues does not match | The `read-only` class is set on the entry node, so the container loses its focus and hover cues |
| Text views that hold prose | Drawn like any text view | Marked as prose so that the translucent pre-edit can be drawn |
| Tiled windows | A shadow around the tiled edges | No shadow on the tiled edges |

The style sheets of the theme carry the rules for these behaviours; on stock they do not match anything and cost
nothing.

## GNOME Shell

| What | On stock GNOME 51 | With the patched Shell |
|---|---|---|
| Theme at start | The stock theme is drawn for the first frames, then the theme loads | The theme of the environment is set before the first frame |
| Theme loading | Normal | An index of the style rules: the style pass is much shorter, notably at the lock screen |
| Overview layout easing | Fixed | An extension can set the easing (used by the choreography of the overview) |
| Blur | The Shell's own effect | The blur node does its own down-scaling (cheaper, and no flicker of text behind it) |
| Extensions at lock and unlock | Session extensions are enabled and disabled in an unspecified order | They are enabled after the unlock transition and disabled after the lock transition, in their enabled order |
| Brightness keys and slider | Linear steps | Steps by perceived brightness |

## Mutter

| What | On stock GNOME 51 | With the patched Mutter |
|---|---|---|
| Pointer | Fixed shape, no fade | The pointer morphs between shapes and fades with the Shell's animations |
| Windows that round only their top corners | Square bottom corners | Rounded bottom corners |
| Fractional scales | The scales Mutter offers | Every scale in 120ths that divides the mode |
| Hardware keys | Not announced to the Shell | `key-pressed` is emitted for every hardware key press (used for haptic feedback) |
| External monitors | No brightness control | DDC/CI backlight (the work of upstream merge request 5273) |

## What this means for the screenshots and the film

The images and the recording in this repository were captured on stock GNOME 51 (Debian testing), with the theme and the
companion extensions of [m3e-gnome-extensions](https://github.com/maximeallanic/m3e-gnome-extensions) installed as
`install.sh` installs them. Nothing in them needs a patched package.

Some of the choreography of the author's desktop (the shelf, the lock-screen timeline, the opening of folders, the
screenshot thumbnail, the quick-settings scroll) is driven by extension code that is not published yet. The theme carries
the rules for those states; they stay unused until the code is. Its absence changes how the transitions look, not
whether the desktop works.
