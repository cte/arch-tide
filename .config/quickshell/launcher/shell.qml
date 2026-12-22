//@ pragma IconTheme Adwaita
// Raycast-style command palette (Tide glass theme).
// Colours, radii, spacing, fonts and timing come from Tide.qml (generated from
// ~/.config/tide/tide.toml). App icons are the white marks in ~/.config/tide/marks,
// shared with the Cmd+Tab switcher; apps without one show their own icon.
//
// Open/close:  Super+Space (Hyprland sends a "launcher\ttoggle" custom event)
//              qs -c launcher ipc call launcher toggle
// Apps:        every visible desktop entry. ./allowlist (next to this file) decides which
//              apps show: its sync script hides the rest (NoDisplay), and runs on each open.
// Ranking:     match quality first, then how often you've launched it
//              (counts kept in ~/.local/state/quickshell/by-shell/<id>/launches.json).
// Running:     Enter on an app that already has a window switches to its most recent one,
//              like Spotlight; Shift+Enter (or Shift+click) opens a new one.
// Windows:     typing 2+ letters also lists open windows whose title or app matches.
// More:        ... and apps the allowlist hides, dimmed, at the end.
// Calculator:  arithmetic ("12*7%", "2^10", "sqrt(2)") shows its result first; Enter copies it.
// Settings:    "wifi", "bluetooth", "sound", "power", "stay awake" open that quick-settings page.
// Emoji:       Super+. (a "launcher\temoji" event) searches emoji, symbols (⌘ → ± € …) and
//              kaomoji; Enter types the pick into the window you were in (wtype, so the
//              clipboard is left alone), Shift+Enter copies it.
// Workspaces:  Super+Shift+N (a "launcher\twsname" event) names the workspace you're on.
// Keys:        type to filter · Up/Down or Ctrl+P/N · Enter opens · Esc closes
//
// Clipboard history: Super+Shift+V (a "launcher\tclipboard" event) opens the palette on
// cliphist's history (Hyprland runs "wl-paste --watch cliphist store"). Enter pastes the
// item into the window you were in (copies it, then sends Ctrl+V); Shift+Enter only copies.
// With the key labelled Alt: +Backspace deletes it, +Shift+P pins text (pins stay on top and
// outlive the history, in ~/.local/state/quickshell/by-shell/<id>/clip-pins.json),
// +Shift+Backspace twice clears the history. The pane on the right previews the item.

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland

ShellRoot {
    // tide/apply.py --reload: pick up a new gen/Tide.qml (token changes), keeping state
    IpcHandler { target: "shell"; function reload(): void { Quickshell.reload(false); } }
    id: root

    // ---- look (Tide) -----------------------------------------------------------
    readonly property color glass:     Tide.glass
    readonly property color edge:      Tide.edge
    readonly property color fg:        Tide.fg
    readonly property color soft:      Tide.soft
    readonly property color dim:       Tide.dim
    readonly property color faint:     Tide.faint
    readonly property color sel:       Tide.hilite
    readonly property color accent:    Tide.accent
    readonly property color keyBg:     Tide.control
    readonly property string font:     Tide.font
    readonly property string iconFont: Tide.iconFont
    readonly property int    panelWidth: mode === "clip" ? 880 : 620
    readonly property int    previewWidth: 320        // clipboard mode's preview pane
    readonly property int    rowHeight:  Tide.rowHeight
    readonly property int    maxListHeight: 9 * Tide.rowHeight + 2 * 34 + 2 * Tide.pad
    readonly property int    markSize:   17

    readonly property string home: Quickshell.env("HOME")
    readonly property string marks: home + "/.config/tide/marks"

    // A desktop entry's white mark: by its id, then its icon name (file stem for icon paths).
    function entryMark(e) {
        const stem = (e.icon || "").split("/").pop().replace(/\.(png|svg|xpm)$/, "");
        return root.markFor([e.id, stem]);
    }

    // ---- white marks (~/.config/tide/marks): listed at start and on each open, matched by name ----
    // markIndex maps a lowercase name to its file (.svg preferred over .png).
    property var markIndex: ({})
    Process {
        id: markList
        command: ["ls", "-1", root.marks]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                const idx = {};
                for (const f of text.split("\n")) {
                    const m = f.match(/^(.+)\.(svg|png)$/);
                    if (!m) continue;
                    const k = m[1].toLowerCase();
                    if (!idx[k] || m[2] === "svg") idx[k] = f;
                }
                root.markIndex = idx;
            }
        }
    }
    // First mark matching any of the names, as a file URL, or "" if none.
    function markFor(names) {
        for (const n of names) {
            const f = n && root.markIndex[n.toLowerCase()];
            if (f) return "file://" + root.marks + "/" + f;
        }
        return "";
    }

    // ---- state -------------------------------------------------------------------
    property bool   open: false
    property string query: ""
    property int    selected: 0          // index into root.selectable
    property var    items: []            // rows: {type:"header",label} | {type:"app"|"win"|"cmd", ...}
    property var    selectable: []       // indices of non-header rows in items
    property string mode: "apps"         // "apps" (apps and commands), "clip" (clipboard history), "emoji",
                                         // or "wsname" (the query names the workspace you're on)
    property var    clips: []            // clipboard history: {id, line, name, image, info}
    property bool   clipsLoaded: false

    // Desktop entries load lazily; depending on the count rebuilds once they arrive.
    readonly property int entryCount: DesktopEntries.applications.values.length
    onEntryCountChanged: rebuild()
    onQueryChanged: { selected = 0; rebuild(); }

    // ---- built-in commands ---------------------------------------------------------
    // keys: its shortcut, shown on the row as key caps, by the labels on the keys (Ctrl and Alt are
    // swapped, see README). Keep in step with the binds in ~/.config/hypr/hyprland.lua.
    readonly property var commands: [
        { name: "Lock screen",      glyph: 0xE10B, keywords: "lock", keys: ["Super", "Esc"],
          cmd: ["loginctl", "lock-session"] },
        { name: "Sleep",            glyph: 0xE11E, keywords: "suspend sleep", keys: ["Super", "⇧", "Esc"],
          cmd: ["systemctl", "suspend"] },
        { name: "Next wallpaper",   glyph: 0xE0F6, keywords: "wallpaper background", keys: ["Super", "Alt", "→"],
          cmd: [home + "/.config/hypr/scripts/wallpaper.sh", "next"] },
        { name: "Random wallpaper", glyph: 0xE15E, keywords: "wallpaper background shuffle", keys: ["Super", "W"],
          cmd: [home + "/.config/hypr/scripts/wallpaper.sh", "random"] },
        { name: "Clipboard history", glyph: 0xE085, keywords: "clipboard paste copied history", keys: ["Super", "⇧", "V"],
          action: "clip" },
        { name: "Emoji & symbols",  glyph: 0xE164, keywords: "emoji symbols kaomoji smiley special characters", keys: ["Super", "."],
          action: "emoji" },
        { name: "Capture…",         glyph: 0xE064, keywords: "screenshot capture record screen recording timer delay ocr", keys: ["Alt", "⇧", "5"],
          cmd: ["qs", "-c", "tide", "ipc", "call", "capture", "toggle"] },
        { name: "Name this workspace…", glyph: 0xE17F, keywords: "workspace name rename label desktop", keys: ["Super", "⇧", "N"],
          action: "wsname" },
        { name: "Pick a colour",    glyph: 0xE13B, keywords: "colour color picker eyedropper hex pipette", keys: ["Super", "⇧", "X"],
          cmd: [home + "/.config/hypr/scripts/pick-color.sh"] },
        { name: "Clear clipboard history", glyph: 0xE222, keywords: "clipboard clear wipe erase history",
          cmd: ["cliphist", "wipe"] },
        // Settings: quick settings (tide), opened on the page
        { name: "Wi-Fi",            glyph: 0xE1AE, keywords: "wifi wireless network internet settings", settings: true,
          cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "open", "wifi"] },
        { name: "Bluetooth",        glyph: 0xE05C, keywords: "bluetooth devices headphones pair settings", settings: true,
          cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "open", "bt"] },
        { name: "Sound",            glyph: 0xE1AB, keywords: "sound audio output speakers microphone input volume settings", settings: true,
          cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "open", "sound"] },
        { name: "Power mode",       glyph: 0xE1BF, keywords: "power profile performance battery saver settings", settings: true,
          cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "open", "power"] },
        { name: "Stay awake",       glyph: 0xE1E0, keywords: "stay awake caffeine keep awake idle inhibit settings", settings: true,
          cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "open", "awake"] },
        { name: "Night light",      glyph: 0xE17A, keywords: "night light shift warm color temperature blue light settings", settings: true,
          verb: "Toggle", cmd: ["qs", "-c", "tide", "ipc", "call", "quick", "night"] },
        { name: "Do not disturb",   glyph: 0xE05A, keywords: "do not disturb dnd focus quiet notifications settings", settings: true, keys: ["Super", "⇧", "D"],
          verb: "Toggle", cmd: ["qs", "-c", "tide", "ipc", "call", "notifications", "dnd"] },
    ]

    // ---- apps the allowlist hides (sync-allowlist.py marks their hiding copies) -------------
    property var hiddenIds: ({})
    onHiddenIdsChanged: if (open) rebuild()
    Process {
        id: hiddenList
        command: ["sh", "-c", 'grep -l "^X-Fuzzel-Allowlist=hidden" "$HOME"/.local/share/applications/*.desktop 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                const ids = {};
                for (const f of text.split("\n")) {
                    const m = f.match(/([^/]+)\.desktop$/);
                    if (m) ids[m[1]] = true;
                }
                root.hiddenIds = ids;
            }
        }
    }

    // ---- emoji, symbols and kaomoji -------------------------------------------------------
    // Emoji from Unicode's emoji-test.txt (package unicode-emoji): fully-qualified ones, without
    // the skin-tone variants. Read the first time the picker opens.
    property var emojiList: []
    Process {
        id: emojiFile
        command: ["cat", "/usr/share/unicode/emoji/emoji-test.txt"]
        stdout: StdioCollector { onStreamFinished: root.parseEmoji(text) }
    }
    function parseEmoji(text) {
        {
            const out = [];
            let group = "";
            for (const line of text.split("\n")) {
                if (line.startsWith("# group: ")) { group = line.slice(9); continue; }
                const m = line.match(/; fully-qualified\s+# (\S+) E[\d.]+ (.+)$/);
                if (!m || m[2].includes("skin tone") || group === "Component") continue;
                out.push({ ch: m[1], name: m[2], group: group.replace(/ & .*/, "") });
            }
            root.emojiList = out;
            root.rebuild();
        }
    }
    readonly property var symbols: [
        ["⌘", "command key"], ["⌥", "option key"], ["⇧", "shift key"], ["⌃", "control key"], ["⏎", "return key enter"],
        ["⌫", "backspace delete key"], ["⎋", "escape key"], ["⇥", "tab key"], ["⌦", "forward delete key"],
        ["→", "right arrow"], ["←", "left arrow"], ["↑", "up arrow"], ["↓", "down arrow"], ["↔", "left right arrow"],
        ["⇒", "double right arrow implies"], ["⇐", "double left arrow"], ["⇔", "double left right arrow iff"], ["↩", "return arrow"],
        ["±", "plus minus"], ["×", "multiplication times"], ["÷", "division divide"], ["≈", "approximately equal"],
        ["≠", "not equal"], ["≤", "less than or equal"], ["≥", "greater than or equal"], ["∞", "infinity"], ["√", "square root"],
        ["∑", "sum sigma"], ["∆", "delta increment"], ["π", "pi"], ["µ", "micro mu"], ["°", "degree"], ["‰", "per mille"],
        ["½", "one half fraction"], ["¼", "one quarter fraction"], ["¾", "three quarters fraction"], ["²", "superscript two squared"], ["³", "superscript three cubed"],
        ["€", "euro currency"], ["£", "pound sterling currency"], ["¥", "yen yuan currency"], ["¢", "cent currency"], ["₹", "rupee currency"], ["₿", "bitcoin currency"],
        ["—", "em dash"], ["–", "en dash"], ["…", "ellipsis"], ["•", "bullet"], ["·", "middle dot interpunct"],
        ["“", "left double quote"], ["”", "right double quote"], ["‘", "left single quote"], ["’", "right single quote apostrophe"],
        ["«", "left guillemet"], ["»", "right guillemet"], ["′", "prime feet minutes"], ["″", "double prime inches seconds"],
        ["©", "copyright"], ["®", "registered"], ["™", "trademark"], ["§", "section"], ["¶", "pilcrow paragraph"], ["†", "dagger"], ["‡", "double dagger"],
        ["✓", "check mark tick"], ["✗", "ballot x cross"], ["★", "black star"], ["☆", "white star"], ["♥", "heart suit"], ["※", "reference mark"],
        ["¿", "inverted question mark"], ["¡", "inverted exclamation"], ["ß", "sharp s eszett"], ["æ", "ae ligature"], ["ø", "o slash"], ["ñ", "n tilde"],
    ]
    readonly property var kaomoji: [
        ["¯\\_(ツ)_/¯", "shrug"], ["(╯°□°)╯︵ ┻━┻", "table flip angry"], ["┬─┬ノ( º _ ºノ)", "put the table back calm"],
        ["( ͡° ͜ʖ ͡°)", "lenny face"], ["ಠ_ಠ", "look of disapproval"], ["(づ｡◕‿‿◕｡)づ", "hug"], ["ʕ•ᴥ•ʔ", "bear"],
        ["(ノ◕ヮ◕)ノ*:･ﾟ✧", "sparkles excited magic"], ["ᕕ( ᐛ )ᕗ", "happy walk"], ["(｡•́︿•̀｡)", "sad pout"],
        ["(•_•) ( •_•)>⌐■-■ (⌐■_■)", "deal with it sunglasses"], ["¯\\(°_o)/¯", "confused shrug"], ["(ง •̀_•́)ง", "fight me determined"],
        ["(✿◠‿◠)", "flower happy"], ["(T_T)", "crying"], ["(^_^)", "smile"], ["(¬_¬)", "suspicious side eye"],
    ]
    function emojiRows(q) {
        const rows = [];
        const add = (ch, name, kind, tag) => {
            const key = "emoji:" + ch;
            const s = q ? scoreFields(q, [name, tag]) : 1;
            if (s > 0) rows.push({ type: "emoji", key: key, ch: ch, kind: kind, name: kind === "kaomoji" ? ch : name,
                                   verb: "Type", tag: kind === "kaomoji" ? name : tag, score: s, uses: launchCount(key) });
        };
        for (const e of root.emojiList) add(e.ch, e.name, "emoji", e.group);
        for (const [ch, name] of root.symbols) add(ch, name, "symbol", "Symbol");
        for (const [ch, name] of root.kaomoji) add(ch, name, "kaomoji", "Kaomoji");
        return rows;
    }

    // ---- calculator ----------------------------------------------------------------
    // A small parser, not eval(): numbers, + - * / % ^ ( ), × ÷, "x" between numbers,
    // a trailing % (12% = 0.12), and sqrt sin cos tan ln log abs round floor ceil, pi, e.
    // Returns null for anything that isn't a whole expression with an operator or function.
    function calc(src) {
        const s = src.replace(/×/g, "*").replace(/÷/g, "/").replace(/(\d)\s*x\s*(?=[\d(.])/g, "$1*").replace(/,/g, "").toLowerCase();
        if (!/\d/.test(s) || !/[-+*/^%()]|sqrt|sin|cos|tan|ln|log|abs|round|floor|ceil|pi/.test(s)) return null;
        if (/^\s*[-+]?\s*[\d.]+\s*$/.test(s)) return null;           // a lone number
        let i = 0, pct = false;          // pct: the last term was a bare percentage, like "15%"
        const fns = { sqrt: Math.sqrt, sin: Math.sin, cos: Math.cos, tan: Math.tan, ln: Math.log,
                      log: Math.log10, abs: Math.abs, round: Math.round, floor: Math.floor, ceil: Math.ceil };
        const ws = () => { while (s[i] === " ") i++; };
        const peek = () => { ws(); return s[i]; };
        function primary() {
            const c = peek();
            if (c === "(") { i++; const v = expr(); if (peek() !== ")") throw 0; i++; return v; }
            if (c === "-") { i++; return -power(); }
            if (c === "+") { i++; return power(); }
            const num = /^(\d+\.?\d*|\.\d+)(e[-+]?\d+)?/.exec(s.slice(i));
            if (num) { i += num[0].length; return parseFloat(num[0]); }
            const word = /^[a-z]+/.exec(s.slice(i));
            if (!word) throw 0;
            i += word[0].length;
            if (word[0] === "pi") return Math.PI;
            if (word[0] === "e") return Math.E;
            if (!fns[word[0]]) throw 0;
            return fns[word[0]](primary());
        }
        function postfix() {
            let v = primary();
            pct = false;
            while (peek() === "%" && !/^\s*[\d(.]/.test(s.slice(i + 1))) { i++; v /= 100; pct = true; }
            return v;
        }
        function power() {
            const b = postfix();
            if (peek() === "^") { i++; return Math.pow(b, power()); }
            return b;
        }
        function term() {
            let v = power();
            let any = pct;                                        // a factor was a percentage
            for (;;) {
                const c = peek();
                if (c !== "*" && c !== "/" && c !== "%" && c !== "(") { pct = any; return v; }
                if (c === "*") { i++; v *= power(); }
                else if (c === "/") { i++; v /= power(); }
                else if (c === "%") { i++; v %= power(); }
                else v *= power();                                // 2(3+4)
                any = any || pct;
            }
        }
        function expr() {
            let v = term();
            for (;;) {
                const c = peek();
                // 100 - 15% is 85, as on a calculator: a percentage is of what it's added to
                if (c === "+") { i++; const t = term(); v += pct ? v * t : t; }
                else if (c === "-") { i++; const t = term(); v -= pct ? v * t : t; }
                else return v;
            }
        }
        try {
            const v = expr();
            if (peek() !== undefined || !isFinite(v)) return null;
            return Math.abs(v) >= 1e15 || (v !== 0 && Math.abs(v) < 1e-9) ? v.toExponential(6).replace(/\.?0+e/, "e")
                 : String(parseFloat(v.toPrecision(12)));
        } catch (e) { return null; }
    }

    // ---- clipboard history (cliphist) ----------------------------------------------------
    readonly property string clipCache: home + "/.cache/quickshell/clipboard"
    Process {
        id: clipList
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of text.split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0) continue;
                    const id = line.slice(0, tab), body = line.slice(tab + 1);
                    // Images list as "[[ binary data 52 KiB png 1920x1080 ]]"
                    const m = body.match(/^\[\[ binary data (.+?) (\w+) (\d+x\d+) \]\]$/);
                    if (m) out.push({ type: "clip", key: "clip", id: id, line: line, image: true, ext: m[2],
                                      name: "Image  " + m[3].replace("x", " × "), info: m[2].toUpperCase() + " · " + m[1] });
                    else out.push({ type: "clip", key: "clip", id: id, line: line, image: false,
                                    name: body.replace(/\s+/g, " ").trim() || "(blank)" });
                }
                root.clips = out;
                root.clipsLoaded = true;
                root.rebuild();
            }
        }
    }
    // Full text, or the image saved to a file, of the selected item for the preview pane.
    property string previewText: ""
    property string previewImage: ""
    Process {
        id: clipPreview
        property string forId: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.current || root.current.id !== clipPreview.forId) return;
                if (root.current.image) root.previewImage = "file://" + text.trim();
                else root.previewText = text;
            }
        }
    }
    function loadPreview() {
        previewText = ""; previewImage = "";
        const c = current;
        if (mode !== "clip" || !c || c.type !== "clip") return;
        if (c.pinned) { previewText = c.text.slice(0, 6000); return; }
        clipPreview.running = false;
        clipPreview.forId = c.id;
        clipPreview.command = c.image
            ? ["sh", "-c", 'mkdir -p "$2" && f="$2/$1.$3" && { [ -s "$f" ] || cliphist decode "$1" > "$f"; } && echo "$f"',
               "sh", c.id, clipCache, c.ext]
            : ["sh", "-c", 'cliphist decode "$1" | head -c 6000', "sh", c.id];
        clipPreview.running = true;
    }
    onCurrentChanged: loadPreview()
    function deleteClip(item) {
        if (!item || item.type !== "clip") return;
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root);
        p.command = ["sh", "-c", 'printf "%s\n" "$1" | cliphist delete', "sh", item.line];
        p.exited.connect(() => { p.destroy(); clipList.running = true; });
        p.running = true;
    }
    FileView {
        id: pinStore
        path: Quickshell.statePath("clip-pins.json")
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: writeAdapter()
        JsonAdapter {
            id: pinData
            property var pins: []          // texts, newest pin first
        }
    }
    function unpin(text) { pinData.pins = pinData.pins.filter(t => t !== text); rebuild(); }
    function togglePin(item) {
        if (!item || item.type !== "clip" || item.image) return;
        if (item.pinned) { unpin(item.text); return; }
        const p = Qt.createQmlObject('import Quickshell.Io; Process { stdout: StdioCollector {} }', root);
        p.command = ["cliphist", "decode", item.id];
        p.exited.connect(() => {
            const text = p.stdout.text;
            p.destroy();
            if (!text) return;
            pinData.pins = [text].concat(pinData.pins.filter(t => t !== text));
            root.rebuild();
        });
        p.running = true;
    }
    // Clearing the history can't be undone, so it takes two presses (within 3 s).
    property bool clearArmed: false
    Timer { id: disarm; interval: 3000; onTriggered: root.clearArmed = false }
    function clearHistory() {
        if (!clearArmed) { clearArmed = true; disarm.restart(); return; }
        clearArmed = false;
        const p = Qt.createQmlObject('import Quickshell.Io; Process {}', root);
        p.command = ["cliphist", "wipe"];
        p.exited.connect(() => { p.destroy(); clipList.running = true; });
        p.running = true;
    }
    // Paste: once the panel has closed and the window has its focus back, press Ctrl+V in it
    // (Ghostty pastes on Ctrl+V too).
    Timer {      // type an emoji once the window has its focus back
        id: typeSoon
        property string text: ""
        interval: 220
        onTriggered: Quickshell.execDetached(["wtype", text])
    }
    Timer {
        id: pasteSoon
        interval: 220
        onTriggered: Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.send_shortcut({ mods = "CTRL", key = "V" })'])
    }

    // ---- launch counts (for ranking) -------------------------------------------------
    FileView {
        id: store
        path: Quickshell.statePath("launches.json")
        printErrors: false
        onAdapterUpdated: writeAdapter()
        onLoadFailed: writeAdapter()          // first run: create the file
        JsonAdapter {
            id: counts
            property var launches: ({})
        }
    }
    function launchCount(key) { return counts.launches[key] || 0; }
    function bumpCount(key) {
        const c = Object.assign({}, counts.launches);
        c[key] = (c[key] || 0) + 1;
        counts.launches = c;
    }

    // ---- matching ------------------------------------------------------------------
    // Score how well the query matches text (0 = no match). Prefix > word start >
    // substring > in-order letters (fuzzy).
    // Fuzzy (in-order letters) matching is only tried on names, and only when the letters
    // sit fairly close together, so short queries don't pull in unrelated apps.
    function scoreText(q, text, fuzzy) {
        if (!text) return 0;
        const t = text.toLowerCase();
        if (t === q) return 1000;
        if (t.startsWith(q)) return 800 - t.length;
        const words = t.split(/[\s\-_.]+/);
        for (const w of words) if (w.startsWith(q)) return 600 - t.length;
        if (q.length >= 2 && words.length > 1 && words.map(w => w[0] || "").join("").startsWith(q))
            return 500;                                    // initials: "gc" -> Google Chrome
        const i = t.indexOf(q);
        if (i >= 0) return q.length >= 3 ? 400 - i : 0;   // 1-2 letter mid-word hits are noise
        if (!fuzzy || q.length < 2) return 0;
        let pos = t.indexOf(q[0]), start = pos;
        if (pos < 0) return 0;
        for (const ch of q.slice(1)) {
            const j = t.indexOf(ch, pos + 1);
            if (j < 0) return 0;
            pos = j;
        }
        const span = pos - start + 1;
        if (span > q.length * 3) return 0;
        return Math.max(1, 200 - (span - q.length) * 10);
    }
    function scoreFields(q, fields) {
        let best = 0;
        fields.forEach((f, k) => {
            const s = scoreText(q, f, k === 0);
            // Name matches beat generic-name / keyword matches.
            if (s > 0) best = Math.max(best, k === 0 ? s : s * 0.6);
        });
        return best;
    }

    // ---- open windows (Hyprland) ----------------------------------------------------------
    // Normal workspaces only: the scratchpad and the drop-down terminal have their own keys.
    function openWindows() {
        const out = [];
        for (const t of Hyprland.toplevels.values) {
            const o = t.lastIpcObject || {};
            const ws = t.workspace;
            if (!ws || ws.id < 0 || (ws.name || "").startsWith("special")) continue;
            const cls = o.class || o.initialClass || "";
            const entry = cls ? DesktopEntries.heuristicLookup(cls) : null;
            out.push({ type: "win", key: "win", address: o.address || ("0x" + t.address),
                       title: t.title || o.title || cls, cls: cls, entry: entry,
                       app: entry ? entry.name : cls, ws: ws.name || String(ws.id),
                       recent: o.focusHistoryID ?? 1e9 });
        }
        out.sort((a, b) => a.recent - b.recent);
        return out;
    }
    function focusWindow(address) {
        Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + address + '" })']);
    }

    function rebuild() {
        const q = root.query.trim().toLowerCase();
        if (root.mode === "clip") {
            const rows = [], sel = [];
            const flat = t => t.replace(/\s+/g, " ").trim() || "(blank)";
            const pins = pinData.pins.map(t => ({ type: "clip", key: "clip", pinned: true, text: t, image: false, id: "",
                                                  name: flat(t), info: "Pinned" }))
                                     .filter(c => !q || c.name.toLowerCase().includes(q));
            const pinned = new Set(pins.map(c => c.name));
            const hits = root.clips.filter(c => (!q || c.name.toLowerCase().includes(q)) && !(c.image === false && pinned.has(c.name)));
            if (pins.length) rows.push({ type: "header", label: "Pinned" });
            for (const c of pins) { sel.push(rows.length); rows.push(c); }
            if (hits.length) rows.push({ type: "header", label: "Clipboard history" });
            for (const c of hits) { sel.push(rows.length); rows.push(c); }
            root.items = rows;
            root.selectable = sel;
            if (root.selected >= sel.length) root.selected = Math.max(0, sel.length - 1);
            return;
        }
        if (root.mode === "wsname") {
            const ws = Hyprland.focusedWorkspace, id = ws ? ws.id : 0;
            const cur = ws && ws.name !== String(id) ? ws.name : "";
            const name = root.query.trim().replace(/\s+/g, " ");
            const script = home + "/.config/hypr/scripts/wsname.py";
            const rows = [{ type: "header", label: "Workspace " + id + (cur ? " · " + cur : "") }];
            if (name) rows.push({ type: "cmd", key: "cmd:wsname", name: "Name it “" + name + "”", glyph: 0xE17F,
                                  verb: "Name", tag: "", cmd: [script, name] });
            if (cur) rows.push({ type: "cmd", key: "cmd:wsname", name: "Clear the name", glyph: 0xE28F,
                                 verb: "Clear", tag: "", cmd: [script] });
            root.items = rows;
            root.selectable = rows.map((r, i) => i).filter(i => rows[i].type !== "header");
            root.selected = 0;
            return;
        }
        if (root.mode === "emoji") {
            const all = emojiRows(q), rows = [], sel = [];
            const add = (label, list) => {
                if (!list.length) return;
                rows.push({ type: "header", label: label });
                for (const it of list) { sel.push(rows.length); rows.push(it); }
            };
            if (q) {
                all.sort((a, b) => (b.score - a.score) || (b.uses - a.uses));
                add("Results", all.slice(0, 60));
            } else {         // recently used, then a start on each kind
                add("Recent", all.filter(r => r.uses > 0).sort((a, b) => b.uses - a.uses).slice(0, 12));
                add("Smileys", all.filter(r => r.kind === "emoji").slice(0, 30));
                add("Symbols", all.filter(r => r.kind === "symbol").slice(0, 24));
                add("Kaomoji", all.filter(r => r.kind === "kaomoji"));
            }
            root.items = rows;
            root.selectable = sel;
            if (root.selected >= sel.length) root.selected = Math.max(0, sel.length - 1);
            return;
        }
        const wins = openWindows();
        const apps = [];
        const more = [];
        // The allowlist's hidden apps aren't in DesktopEntries.applications (it leaves out
        // NoDisplay entries), but byId still finds them.
        const hiddenEntries = q.length >= 2 ? Object.keys(root.hiddenIds).map(id => DesktopEntries.byId(id)).filter(e => e) : [];
        for (const e of DesktopEntries.applications.values.concat(hiddenEntries)) {
            const hidden = e.noDisplay;
            if (hidden && root.hiddenIds[e.id] !== true) continue;          // hidden by its own app: stays hidden
            const key = "app:" + e.id;
            const s = q ? scoreFields(q, [e.name, e.genericName, (e.keywords || []).join(" "), e.id]) : 1;
            if (s > 0) (hidden ? more : apps).push({ type: "app", key: key, name: e.name, entry: e, score: s, uses: launchCount(key),
                                   more: hidden, windows: wins.filter(w => w.entry && w.entry.id === e.id) });
        }
        const winHits = [];
        if (q.length >= 2) {
            for (const w of wins) {
                const s = Math.max(scoreText(q, w.title, false), scoreText(q, w.app, false) * 0.6);
                if (s > 0) winHits.push(Object.assign({ name: w.title, score: s }, w));
            }
            winHits.sort((a, b) => (b.score - a.score) || (a.recent - b.recent));
            winHits.splice(6);
        }
        const cmds = [], settings = [];
        for (const c of root.commands) {
            if (c.settings && !q) continue;                       // only when searched for
            const key = "cmd:" + c.name;
            const s = q ? scoreFields(q, [c.name, c.keywords]) : 1;
            if (s > 0) (c.settings ? settings : cmds).push({ type: "cmd", key: key, name: c.name, glyph: c.glyph, cmd: c.cmd, action: c.action, keys: c.keys || [],
                                     verb: c.verb || (c.settings ? "Open" : "Run"), tag: c.settings ? "Settings" : "Command",
                                     score: s, uses: launchCount(key) });
        }
        const result = q ? calc(q) : null;
        const calcRows = result === null ? [] : [{ type: "cmd", key: "", name: "= " + result, value: result, glyph: 0xE1BC,
                                                  action: "copy", verb: "Copy", tag: "Calculator", score: 1000, uses: 0 }];
        const order = (a, b) => (b.score - a.score) || (b.uses - a.uses) || a.name.localeCompare(b.name);
        apps.sort(order);
        cmds.sort(order);
        settings.sort(order);
        more.sort(order);
        more.splice(5);

        const rows = [], sel = [];
        const add = (label, list) => {
            if (!list.length) return;
            rows.push({ type: "header", label: label });
            for (const it of list) { sel.push(rows.length); rows.push(it); }
        };
        // Applications come first unless another section matches much better.
        const sections = [{ label: "Applications", list: apps, lead: 100 },
                          { label: "Windows", list: winHits, lead: 0 },
                          { label: "Settings", list: settings, lead: 0 },
                          { label: "System", list: cmds, lead: 0 }];
        const top = sec => sec.list.length ? sec.list[0].score + sec.lead : -1;
        if (q) sections.sort((a, b) => top(b) - top(a));        // stable: ties keep this order
        add("Calculator", calcRows);                             // a result always leads
        for (const sec of sections) add(sec.label, sec.list);
        add("More", more);                                       // hidden apps always trail
        root.items = rows;
        root.selectable = sel;
        if (root.selected >= sel.length) root.selected = Math.max(0, sel.length - 1);
    }

    readonly property var current: selectable.length ? items[selectable[selected]] : null
    readonly property bool currentRunning: !!current && current.type === "app" && current.windows.length > 0

    function move(delta) {
        if (!selectable.length) return;
        selected = (selected + delta + selectable.length) % selectable.length;
        list.ensureVisible();
    }

    function activate(item, newWindow) {
        if (!item) return;
        if (item.type === "win") { focusWindow(item.address); close(); return; }
        if (item.type === "clip") {              // Enter pastes; Shift+Enter (newWindow) only copies
            if (item.pinned) Quickshell.execDetached(["wl-copy", "--", item.text]);
            else Quickshell.execDetached(["sh", "-c", 'cliphist decode "$1" | wl-copy', "sh", item.id]);
            close();
            if (!newWindow) pasteSoon.restart();
            return;
        }
        if (item.action === "copy") { Quickshell.execDetached(["wl-copy", "--", item.value]); close(); return; }
        if (item.type === "emoji") {              // Enter types it where you were; Shift+Enter copies
            bumpCount(item.key);
            close();
            if (newWindow) Quickshell.execDetached(["wl-copy", "--", item.ch]);
            else { typeSoon.text = item.ch; typeSoon.restart(); }
            return;
        }
        if (item.action === "emoji") { bumpCount(item.key); show("emoji"); return; }
        if (item.action === "wsname") { bumpCount(item.key); show("wsname"); return; }
        bumpCount(item.key);
        if (item.action === "clip") { showClipboard(); return; }
        if (item.type === "app") {
            const e = item.entry;
            if (!newWindow && item.windows && item.windows.length) focusWindow(item.windows[0].address);
            else if (e.runInTerminal) Quickshell.execDetached(["ghostty", "-e"].concat(e.command));
            else e.execute();
        } else {
            Quickshell.execDetached(item.cmd);
        }
        close();
    }

    function show(asMode) {
        mode = asMode || "apps";
        if (mode === "clip") { clipsLoaded = false; clips = []; clipList.running = true; }
        if (mode === "emoji" && !emojiList.length) emojiFile.running = true;
        // Re-apply the allowlist (hides non-listed apps); entries refresh on change.
        Quickshell.execDetached(["python3", "-I", home + "/.config/quickshell/launcher/sync-allowlist.py"]);
        markList.running = true;          // pick up marks added since the last open
        hiddenList.running = true;        // and the apps the allowlist hides
        Hyprland.refreshToplevels();      // fresh classes and focus order for running apps
        refreshed.restart();
        query = "";
        input.text = "";
        selected = 0;
        rebuild();
        loadPreview();
        hoverOrigin = null;
        open = true;
        list.contentY = 0;
        input.forceActiveFocus();
    }
    Timer { id: refreshed; interval: 150; onTriggered: if (root.open && root.mode === "apps") root.rebuild() }
    function close() { open = false; }
    function toggle() { open ? close() : show(); }
    function showClipboard() { show("clip"); }
    function toggleClipboard() { open && mode === "clip" ? close() : showClipboard(); }
    function toggleEmoji() { open && mode === "emoji" ? close() : show("emoji"); }
    function toggleWsName() { open && mode === "wsname" ? close() : show("wsname"); }

    // Hover selects a row only after the pointer really moves. When the palette opens
    // under a parked pointer, Wayland reports a position anyway; that first report is
    // remembered and ignored until the pointer travels a few pixels from it.
    property var hoverOrigin: null
    function hoverMoved(x, y) {
        if (hoverOrigin === true) return true;
        if (hoverOrigin === null) { hoverOrigin = Qt.point(x, y); return false; }
        if (Math.abs(x - hoverOrigin.x) + Math.abs(y - hoverOrigin.y) > 4) { hoverOrigin = true; return true; }
        return false;
    }

    // ---- triggers --------------------------------------------------------------------
    IpcHandler {
        target: "launcher"
        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.close(); }
        function clipboard(): void { root.toggleClipboard(); }
        function clipboardSearch(text: string): void { root.showClipboard(); input.text = text; }
        function emoji(): void { root.toggleEmoji(); }
        function emojiSearch(text: string): void { root.show("emoji"); input.text = text; }
        // Open with text already typed (handy for testing and scripts).
        function search(text: string): void { root.show(); input.text = text; }
        // Launch the top result for some text, e.g. "qs -c launcher ipc call launcher launch slack".
        function launch(text: string): void { root.show(); input.text = text; root.activate(root.current); }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "custom") return;
            const f = event.data.trim().split("\t");
            if (f[0] === "launcher" && f[1] === "toggle") root.toggle();
            if (f[0] === "launcher" && f[1] === "clipboard") root.toggleClipboard();
            if (f[0] === "launcher" && f[1] === "emoji") root.toggleEmoji();
            if (f[0] === "launcher" && f[1] === "wsname") root.toggleWsName();
        }
    }

    // ---- window ------------------------------------------------------------------------
    PanelWindow {
        id: panel
        visible: root.open

        screen: {
            const m = Hyprland.focusedMonitor;
            for (const s of Quickshell.screens) if (m && s.name === m.name) return s;
            return Quickshell.screens[0];
        }

        // Full-screen, transparent: clicking outside the palette closes it.
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "launcher"            // Hyprland's blur-palette layer rule matches this
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        MouseArea { anchors.fill: parent; onClicked: root.close() }

        Rectangle {
            id: box
            x: (parent.width - width) / 2
            y: Math.round(parent.height * 0.16)
            width: root.panelWidth
            height: header.height + 1 + listWrap.height + 1 + footer.height
            radius: Tide.radiusPanel
            color: root.glass
            border.color: root.edge
            border.width: 1
            clip: true

            MouseArea { anchors.fill: parent }   // swallow clicks so they don't close

            // -- search header
            Item {
                id: header
                width: parent.width; height: 56
                TextInput {
                    id: input
                    anchors { left: parent.left; right: parent.right; leftMargin: Tide.inset + Tide.pad; rightMargin: Tide.inset + Tide.pad
                              verticalCenter: parent.verticalCenter }
                    color: root.fg
                    selectionColor: Qt.rgba(111/255, 211/255, 238/255, 0.35)
                    selectedTextColor: root.fg
                    font { family: root.font; pixelSize: 16 }
                    clip: true
                    onTextChanged: root.query = text

                    Text {
                        visible: !input.text
                        text: root.mode === "clip" ? "Search clipboard history…" : root.mode === "emoji" ? "Search emoji and symbols…"
                            : root.mode === "wsname" ? "Name for this workspace…" : "Search for apps and commands…"
                        color: root.faint
                        font: input.font
                    }

                    Keys.onPressed: (ev) => {
                        const ctrl = ev.modifiers & Qt.ControlModifier;
                        if (ev.key === Qt.Key_Escape) { root.close(); ev.accepted = true; }
                        else if (root.mode === "clip" && ctrl && (ev.modifiers & Qt.ShiftModifier) && ev.key === Qt.Key_P) { root.togglePin(root.current); ev.accepted = true; }
                        else if (root.mode === "clip" && ctrl && (ev.modifiers & Qt.ShiftModifier) && ev.key === Qt.Key_Backspace) { root.clearHistory(); ev.accepted = true; }
                        else if (root.mode === "clip" && ctrl && ev.key === Qt.Key_Backspace) {
                            if (root.current && root.current.pinned) root.unpin(root.current.text); else root.deleteClip(root.current);
                            ev.accepted = true;
                        }
                        else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { root.activate(root.current, ev.modifiers & Qt.ShiftModifier); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab || (ctrl && (ev.key === Qt.Key_N || ev.key === Qt.Key_J))) { root.move(1); ev.accepted = true; }
                        else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab || (ctrl && (ev.key === Qt.Key_P || ev.key === Qt.Key_K))) { root.move(-1); ev.accepted = true; }
                        else if (ev.key === Qt.Key_PageDown) { root.move(Math.min(8, root.selectable.length - 1 - root.selected)); ev.accepted = true; }
                        else if (ev.key === Qt.Key_PageUp) { root.move(-Math.min(8, root.selected)); ev.accepted = true; }
                    }
                }
            }
            Rectangle { y: header.height; width: parent.width; height: 1; color: root.edge }

            // -- results
            Item {
                id: listWrap
                y: header.height + 1
                width: root.mode === "clip" ? parent.width - root.previewWidth - 1 : parent.width
                height: root.mode === "clip" ? root.maxListHeight
                      : root.items.length ? Math.min(column.height + 2 * Tide.pad, root.maxListHeight) : 64

                Text {
                    visible: !root.items.length
                    anchors.centerIn: parent
                    text: root.mode !== "clip" ? "No results"
                        : !root.clipsLoaded ? "" : root.query ? "No matches" : "Nothing copied yet"
                    color: root.dim
                    font { family: root.font; pixelSize: 13 }
                }

                Flickable {
                    id: list
                    anchors { fill: parent; margins: Tide.pad }
                    contentHeight: column.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Scroller { id: listScroll; flick: list }

                    function ensureVisible() {
                        const it = rep.itemAt(root.selectable[root.selected]);
                        if (!it) return;
                        // Keep the section header above the first row in view too.
                        const top = root.selected === 0 ? 0 : it.y;
                        if (top < contentY) contentY = top;
                        else if (it.y + it.height > contentY + height) contentY = it.y + it.height - height;
                    }

                    Column {
                        id: column
                        width: list.width - listScroll.gutter
                        Repeater {
                            id: rep
                            model: root.items
                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property bool isHeader: modelData.type === "header"
                                readonly property bool isSel: !isHeader && root.selectable[root.selected] === index
                                width: column.width
                                height: isHeader ? (index === 0 ? 26 : 34) : root.rowHeight

                                // section label
                                Text {
                                    visible: row.isHeader
                                    anchors { left: parent.left; leftMargin: Tide.inset; bottom: parent.bottom; bottomMargin: 6 }
                                    text: row.isHeader ? row.modelData.label : ""
                                    color: root.dim
                                    font { family: root.font; pixelSize: 11; letterSpacing: 0.2 }
                                }

                                // result row (an app the allowlist hides is dimmed)
                                Rectangle {
                                    visible: !row.isHeader
                                    opacity: row.modelData.more && !row.isSel ? 0.55 : 1
                                    anchors.fill: parent
                                    radius: Tide.radiusRow
                                    color: row.isSel ? root.sel : "transparent"
                                    Behavior on color { ColorAnimation { duration: Tide.fast } }

                                    // App: white mark if there is one, else the app's own icon
                                    Image {
                                        id: appIcon
                                        readonly property bool hasApp: row.modelData.type === "app" || row.modelData.type === "win"
                                        readonly property var entry: hasApp ? row.modelData.entry : null
                                        readonly property string mark: !hasApp ? "" : entry ? root.entryMark(entry) : root.markFor([row.modelData.cls])
                                        readonly property bool isMark: mark !== ""
                                        visible: hasApp
                                        anchors { left: parent.left; leftMargin: Tide.inset + (20 - width) / 2; verticalCenter: parent.verticalCenter }
                                        width: isMark ? root.markSize : 20; height: width
                                        sourceSize { width: 60; height: 60 }
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true; mipmap: true
                                        opacity: isMark && !row.isSel ? 0.85 : 1.0
                                        source: !hasApp ? ""
                                              : isMark ? mark
                                              : ((entry && Quickshell.iconPath(entry.icon, true))
                                                 || Quickshell.iconPath("application-x-executable", ""))
                                    }
                                    // Command: a plain white glyph, like the marks
                                    Text {
                                        visible: row.modelData.type === "cmd" || row.modelData.type === "clip" || (row.modelData.type === "emoji" && row.modelData.kind !== "kaomoji")
                                        anchors { left: parent.left; leftMargin: Tide.inset; verticalCenter: parent.verticalCenter }
                                        width: 20
                                        horizontalAlignment: Text.AlignHCenter
                                        text: row.modelData.type === "cmd" ? String.fromCodePoint(row.modelData.glyph)
                                            : row.modelData.type === "clip" ? String.fromCodePoint(row.modelData.image ? 0xE0F6 : 0xE085)
                                            : row.modelData.type === "emoji" ? row.modelData.ch : ""
                                        color: root.fg
                                        opacity: row.isSel ? 1.0 : 0.85
                                        font { family: row.modelData.type !== "emoji" ? root.iconFont : row.modelData.kind === "emoji" ? "Noto Color Emoji" : root.font
                                               pixelSize: root.markSize }
                                    }
                                    Text {
                                        anchors { left: parent.left; leftMargin: Tide.inset + 20 + 12; right: keyCaps.left; rightMargin: 12
                                                  verticalCenter: parent.verticalCenter }
                                        text: row.isHeader ? "" : row.modelData.name
                                        color: row.isSel ? root.fg : root.soft
                                        elide: Text.ElideRight
                                        font { family: root.font; pixelSize: Tide.size; weight: Font.Medium }
                                    }
                                    // A command's shortcut, as key caps like the footer's
                                    Row {
                                        id: keyCaps
                                        anchors { right: kind.left; rightMargin: keys.length ? 10 : 0; verticalCenter: parent.verticalCenter }
                                        readonly property var keys: row.modelData.keys || []
                                        spacing: 3
                                        Repeater {
                                            model: keyCaps.keys
                                            delegate: Rectangle {
                                                required property string modelData
                                                width: Math.max(18, capText.implicitWidth + 10); height: 18; radius: 5
                                                color: root.keyBg
                                                Text {
                                                    id: capText
                                                    anchors.centerIn: parent
                                                    text: parent.modelData
                                                    color: root.dim
                                                    font { family: root.font; pixelSize: 11 }
                                                }
                                            }
                                        }
                                    }
                                    Text {
                                        id: kind
                                        anchors { right: parent.right; rightMargin: Tide.inset; verticalCenter: parent.verticalCenter }
                                        width: Math.max(implicitWidth, 56)     // the key caps stay put as "Command" turns to "Run"
                                        horizontalAlignment: Text.AlignRight
                                        readonly property bool running: row.modelData.type === "app" && row.modelData.windows.length > 0
                                        text: row.modelData.type === "app" ? (row.isSel ? (running ? "Switch to" : "Open") : (running ? "Running" : row.modelData.more ? "Not in your list" : "Application"))
                                            : row.modelData.type === "win" ? (row.isSel ? "Switch to" : row.modelData.app + " · " + row.modelData.ws)
                                            : row.modelData.type === "clip" ? (row.isSel ? "Paste" : (row.modelData.info || ""))
                                            : (row.isSel ? (row.modelData.verb || "Run") : (row.modelData.tag || "Command"))
                                        color: root.faint
                                        font { family: root.font; pixelSize: 11 }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        // Only real mouse movement moves the selection, so a parked
                                        // pointer doesn't steal it while you type.
                                        onPositionChanged: (m) => {
                                            const p = mapToItem(null, m.x, m.y);
                                            if (!root.hoverMoved(p.x, p.y)) return;
                                            const i = root.selectable.indexOf(row.index);
                                            if (i >= 0 && i !== root.selected) root.selected = i;
                                        }
                                        onClicked: (m) => root.activate(row.modelData, m.modifiers & Qt.ShiftModifier)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // -- clipboard preview: the selected item's full text, or the image
            Rectangle {
                visible: root.mode === "clip"
                x: listWrap.width; y: listWrap.y
                width: 1; height: listWrap.height
                color: root.edge
            }
            Item {
                id: preview
                visible: root.mode === "clip"
                x: listWrap.width + 1; y: listWrap.y
                width: root.previewWidth; height: listWrap.height
                clip: true

                Image {
                    visible: root.current && root.current.image === true
                    anchors { fill: parent; margins: Tide.pad + Tide.inset }
                    source: visible ? root.previewImage : ""
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true; mipmap: true
                }
                Text {
                    visible: root.current && root.current.image === false
                    anchors { fill: parent; margins: Tide.pad + Tide.inset }
                    text: root.previewText
                    color: root.soft
                    wrapMode: Text.Wrap          // words; very long words still break
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font { family: Tide.mono; pixelSize: 12 }
                    lineHeight: 1.15
                }
            }
            Rectangle { y: listWrap.y + listWrap.height; width: parent.width; height: 1; color: root.edge }

            // -- footer: selected item + key hints
            Item {
                id: footer
                y: listWrap.y + listWrap.height + 1
                width: parent.width; height: 38

                Row {
                    anchors { left: parent.left; leftMargin: Tide.inset + Tide.pad; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.clearArmed ? "Press again to clear the clipboard history (pins stay)"
                            : root.current ? root.current.name : ""
                        color: root.clearArmed ? Tide.warn : root.dim
                        elide: Text.ElideRight
                        width: Math.min(implicitWidth, footer.width - hints.width - 2 * (Tide.inset + Tide.pad) - 16)
                        font { family: root.font; pixelSize: 12 }
                    }
                }

                Row {
                    id: hints
                    anchors { right: parent.right; rightMargin: Tide.inset + Tide.pad; verticalCenter: parent.verticalCenter }
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "↵"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.current && (root.current.type === "cmd" || root.current.type === "emoji") ? (root.current.verb || "Run")
                            : root.mode === "clip" ? "Paste"
                            : root.currentRunning || (root.current && root.current.type === "win") ? "Switch to" : "Open"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { width: 12; height: 1 }
                    // A running app: Shift+Enter opens another window
                    Rectangle {
                        visible: root.currentRunning
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "⇧ ↵"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        visible: root.currentRunning
                        anchors.verticalCenter: parent.verticalCenter
                        text: "New window"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { visible: root.currentRunning; width: 12; height: 1 }
                    // Clipboard: Shift+Enter copies without pasting; Alt+Shift+P pins (text)
                    Rectangle {
                        visible: root.mode === "clip"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "⇧ ↵"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        visible: root.mode === "clip"
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Copy"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { visible: root.mode === "clip"; width: 12; height: 1 }
                    Rectangle {
                        visible: root.mode === "clip" && !!root.current && !root.current.image
                        anchors.verticalCenter: parent.verticalCenter
                        width: 54; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "Alt ⇧ P"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        visible: root.mode === "clip" && !!root.current && !root.current.image
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.current && root.current.pinned ? "Unpin" : "Pin"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { visible: root.mode === "clip" && !!root.current && !root.current.image; width: 12; height: 1 }
                    // Delete (clipboard mode): Ctrl+Backspace, pressed with the key labelled Alt
                    Rectangle {
                        visible: root.mode === "clip"
                        anchors.verticalCenter: parent.verticalCenter
                        width: 46; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "Alt ⌫"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        visible: root.mode === "clip"
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Delete"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                    Item { visible: root.mode === "clip"; width: 12; height: 1 }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30; height: 18; radius: 5; color: root.keyBg
                        Text { anchors.centerIn: parent; text: "Esc"; color: root.dim; font { family: root.font; pixelSize: 11 } }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Close"
                        color: root.dim; font { family: root.font; pixelSize: 12 }
                    }
                }
            }
        }
    }
}
