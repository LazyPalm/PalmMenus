Scriptname lpMenus
{Palm Menus - shared menu framework entry point (bare script, all globals, no state).

Pattern (mirrors UIExtensions so it is instantly familiar):
    lpListMenu m = lpMenus.GetListMenu()
    m.SetTitle("...")            ; optional
    m.AddEntryItem("...")
    m.OpenMenu()                 ; blocks until answered
    int i = m.GetResultInt()     ; -1 = cancelled
    string s = m.GetResultString()

One-shot helpers: lpMenus.List(), lpMenus.Confirm()/ConfirmArr() (return the
selected button text, "" on cancel), lpMenus.Text().

Backend: Magelight UI when lpMenus.PreferMagelight(true) AND the host is present;
otherwise UIExtensions. A refused Magelight open falls back to UIExtensions for
that call, so a consumer's flow never dead-ends. Consuming mods own their own
preference switch (BindingUpdated reads its start.json and calls PreferMagelight
once per load) - this framework never reads another mod's files.

Magelight bridge design (proven in the BindingUpdated spike): one shared fullscreen
view; Papyrus pushes a JSON payload with Magelight.Call(view, "showPage", json);
the page writes the answer into window.__pending; the OpenMenu wait loop pulls it
with EvalAsync (token "<kind><session>|<payload>") arriving as ModEvent
Magelight_JSResult. Escape exits UI mode host-side -> Magelight_UIModeExited ->
cancel. Handlers filter by token, so double delivery is harmless and stale pulls
are dropped.}

string function ModId() global
    return "LazyPalm.Menus"
endfunction

string function ViewName() global
    ;distinctive on purpose: plain words like 'menu' proved unreliable crossing
    ;the Papyrus->DLL boundary (host compares view names case-sensitively)
    return "palmmenu"
endfunction

bool function HostReady() global
    ;file-check first: GetVersion() logs an error per call when the DLL is absent
    if !MiscUtil.FileExists("Data/SKSE/Plugins/Magelight.dll")
        return false
    endif
    int host = Magelight.GetVersion()
    if host < 10900
        return false
    endif
    return Magelight.IsReady()
endfunction

bool function NativeDialogueOpen() global
    return UI.IsMenuOpen("Dialogue Menu") || UI.IsMenuOpen("Console Native UI Menu")
endfunction

;---- backend preference (owned by the consuming mod) ----

function PreferMagelight(bool on) global
    StorageUtil.SetIntValue(none, "lpMenus_prefer_ml", on as int)
endfunction

bool function PrefersMagelight() global
    return StorageUtil.GetIntValue(none, "lpMenus_prefer_ml", 0) == 1
endfunction

bool function MagelightUsable() global
    return PrefersMagelight() && HostReady()
endfunction

string function BackendName() global
    if MagelightUsable()
        return "magelight"
    else
        return "uiextensions"
    endif
endfunction

;---- menu object accessors (each call starts a fresh session) ----

lpListMenu function GetListMenu() global
    lpListMenu m = Quest.GetQuest("lpMenusListQuest") as lpListMenu
    if m
        m.Begin()
    endif
    return m
endfunction

lpWheelMenu function GetWheelMenu() global
    lpWheelMenu m = Quest.GetQuest("lpMenusWheelQuest") as lpWheelMenu
    if m
        m.Begin()
    endif
    return m
endfunction

lpTextEntry function GetTextEntryMenu() global
    lpTextEntry m = Quest.GetQuest("lpMenusTextQuest") as lpTextEntry
    if m
        m.Begin()
    endif
    return m
endfunction

;---- one-shot helpers ----

int function List(string title, string[] items, bool modal = false) global
    lpListMenu m = GetListMenu()
    if !m
        return -1
    endif
    m.SetTitle(title)
    m.AddEntryItems(items)
    m.SetModal(modal)
    m.OpenMenu()
    return m.GetResultInt()
endfunction

;CSV convenience form (dynamic string[] building in Papyrus is painful):
;"Red,Green,Blue". Blank segments are padding/skips (like ConfirmArr), so the
;returned index refers to the non-blank item order, not the CSV position.
;SplitCsv caps at 64 items. Empty CSV -> -1 without showing a menu.
int function ListCsv(string title, string itemsCsv, bool modal = false) global
    lpListMenu m = GetListMenu()
    if !m
        return -1
    endif
    m.SetTitle(title)
    string[] parts = SplitCsv(itemsCsv)
    int i = 0
    while i < parts.Length
        if parts[i] != ""
            m.AddEntryItem(parts[i])
        endif
        i += 1
    endwhile
    if m.GetEntryCount() == 0
        return -1
    endif
    m.SetModal(modal)
    m.OpenMenu()
    return m.GetResultInt()
endfunction

;CSV form: "Red, Green, Blue" (segments are exact - spaces included).
;Fixed 32-slot split: trailing slots are empty strings, which ConfirmArr skips.
string function Confirm(string body, string buttonsCsv, bool modal = false) global
    return ConfirmArr(body, SplitCsv(buttonsCsv), modal)
endfunction

;Returns the selected button's text, "" on cancel. Empty button strings are skipped.
;modal=true re-prompts until a button is chosen (never returns "").
string function ConfirmArr(string body, string[] buttons, bool modal = false) global
    lpListMenu m = GetListMenu()
    if !m
        return ""
    endif
    m.SetConfirmStyle(true)
    m.SetTitle(body)
    int i = 0
    if buttons
        while i < buttons.Length
            if buttons[i] != ""
                m.AddEntryItem(buttons[i])
            endif
            i += 1
        endwhile
    endif
    if m.GetEntryCount() == 0
        return ""
    endif
    m.SetModal(modal)
    m.OpenMenu()
    return m.GetResultString()
endfunction

string function Text(string prompt, string initial = "", bool modal = false) global
    lpTextEntry m = GetTextEntryMenu()
    if !m
        return ""
    endif
    m.SetText(prompt)
    m.SetInitial(initial)
    m.SetModal(modal)
    m.OpenMenu()
    return m.GetResultString()
endfunction

;Informational message box: Magelight confirm card with a single "OK" button, or
;debug.MessageBox fallback when Magelight is not the active backend. Blocks until OK.
function MessageBox(string body) global
    if MagelightUsable()
        string[] b = new String[1]
        b[0] = "OK"
        ConfirmArr(body, b, true)
    else
        debug.MessageBox(body)
    endif
endfunction

;One-shot 8-slot wheel: buttonN -> slot N-1, slot filled only when enabled and
;the label is not empty (empty slots stay disabled, like the old AddWheelMenuOption
;calls that skip non-applicable options). Returns the chosen slot 0-7, -1 on cancel.
;For icons/actions use GetWheelMenu() directly.
int function ShowWheel(string button1, bool enabled1, string button2 = "", bool enabled2 = false, string button3 = "", bool enabled3 = false, string button4 = "", bool enabled4 = false, string button5 = "", bool enabled5 = false, string button6 = "", bool enabled6 = false, string button7 = "", bool enabled7 = false, string button8 = "", bool enabled8 = false) global
    lpWheelMenu m = GetWheelMenu()
    if !m
        return -1
    endif
    if button1 != "" && enabled1
        m.AddEntryItem(0, button1)
    endif
    if button2 != "" && enabled2
        m.AddEntryItem(1, button2)
    endif
    if button3 != "" && enabled3
        m.AddEntryItem(2, button3)
    endif
    if button4 != "" && enabled4
        m.AddEntryItem(3, button4)
    endif
    if button5 != "" && enabled5
        m.AddEntryItem(4, button5)
    endif
    if button6 != "" && enabled6
        m.AddEntryItem(5, button6)
    endif
    if button7 != "" && enabled7
        m.AddEntryItem(6, button7)
    endif
    if button8 != "" && enabled8
        m.AddEntryItem(7, button8)
    endif
    m.OpenMenu()
    return m.GetResultInt()
endfunction

;---- shared Magelight view helpers (used by every menu script) ----

;Open-path diagnostics for callers/tests: the backend the last OpenMenu actually
;used, and the error when a Magelight open was refused and fell back.
function SetLastBackend(string b) global
    StorageUtil.SetStringValue(none, "lpMenus_last_backend", b)
endfunction

string function GetLastBackend() global
    return StorageUtil.GetStringValue(none, "lpMenus_last_backend", "")
endfunction

function SetLastOpenError(string e) global
    StorageUtil.SetStringValue(none, "lpMenus_last_err", e)
endfunction

string function GetLastOpenError() global
    return StorageUtil.GetStringValue(none, "lpMenus_last_err", "")
endfunction

;---- open-menu bookkeeping for consumer update loops ----
;A Magelight menu opens no MessageBoxMenu, and the UI-mode hold can wobble on the
;Escape re-acquire, so Utility.IsInMenuMode() alone leaves a gap: consumer ModLoop
;ticks could fire while a menu is logically open. MenuOpened/MenuClosed bracket
;every OpenMenu (both backends, modal loops included); MenuIsOpen() lets consumers
;gate. The real-time stamp guards a stale flag after a mid-menu script restart
;(Papyrus has no finally): more than 10 real minutes open counts as stale/closed.
function MenuOpened() global
    StorageUtil.SetIntValue(none, "lpMenus_open", 1)
    StorageUtil.SetFloatValue(none, "lpMenus_open_t", Utility.GetCurrentRealTime())
endfunction

function MenuClosed() global
    StorageUtil.SetIntValue(none, "lpMenus_open", 0)
endfunction

bool function MenuIsOpen() global
    if StorageUtil.GetIntValue(none, "lpMenus_open", 0) != 1
        return false
    endif
    return Utility.GetCurrentRealTime() - StorageUtil.GetFloatValue(none, "lpMenus_open_t", 0.0) < 600.0
endfunction

int function EnsureView() global
    ;register/adopt FIRST: the manifest view (gamepad opt-in lives there) only
    ;becomes reliably FindView-able once the script has adopted the manifest mod;
    ;a name or timing miss falls through to the script-created view as before.
    ;The host compares view names EXACTLY (case-sensitive) and Papyrus string
    ;spelling has proven unreliable, so try every spelling we could ever ship.
    if !Magelight.RegisterMod(ModId(), "Palm Menus")
        return 0
    endif
    int v = Magelight.FindView(ModId(), ViewName())
    if v == 0
        v = Magelight.FindView(ModId(), "Menu")
    endif
    if v == 0
        v = Magelight.FindView(ModId(), "menu")
    endif
    if v != 0
        Magelight.SetHibernate(v, 600000)
        return v
    endif
    ;x=y=w=h=0 -> fullscreen; layer panel
    v = Magelight.CreateView(ModId(), ViewName(), "views/menu/index.html", 0, 0, 0, 0, "panel")
    if v == 0
        return 0
    endif
    Magelight.SetHibernate(v, 600000)
    return v
endfunction

function CloseView(int view, bool hide = true) global    ;hide=false leaves the view painted (modal cancel: the re-show loop re-acquires
    ;UI mode immediately, so the menu never blanks out between attempts)
    if view && hide
        Magelight.ShowView(view, false)
    endif
    Magelight.ReleaseUIMode(ModId())
endfunction

;---- diag-to-log (2026-12-20) ----
;WriteLog mirrors bindc_Util.WriteInformation but lives here: PalmMenus owns its
;own log prefix and its own console gate ("lpmenus_write_to_console"), Trace always.
function WriteLog(string msg) global
    if StorageUtil.GetIntValue(none, "lpmenus_write_to_console", 0) == 1
        MiscUtil.PrintConsole("[LPMENUS]: " + msg)
    endif
    Debug.Trace("[LPMENUS]: " + msg)
endfunction

;A diag dump rides the open menu's own Magelight_JSResult registration (the only
;listener that exists while a menu is open): RequestDiag sets the flag, the next
;loop beat issues the EvalAsync pull of the page's __lpDiag(), OnMlResult logs it.
function RequestDiag() global
    StorageUtil.SetIntValue(none, "lpMenus_diag_req", 1)
endfunction

bool function DiagPending() global
    return StorageUtil.GetIntValue(none, "lpMenus_diag_req", 0) == 1
endfunction

function ClearDiag() global
    StorageUtil.SetIntValue(none, "lpMenus_diag_req", 0)
endfunction

function DiagIssue(int view) global
    Magelight.EvalAsync(view, "(window.__lpDiag ? window.__lpDiag() : 'no-diag-fn')", "lpdiag")
endfunction

function DiagDump() global
    RequestDiag()
    WriteLog("diag requested - lands in log on the next menu open (no listener while no menu is open)")
endfunction

;---- string helpers ----

;CSV split for the one-shot convenience forms. Fixed 64-slot array: trailing
;slots are empty strings, which ConfirmArr/ListCsv skip (caps input at 64 items).
string[] function SplitCsv(string csv) global
    string[] out = new String[64]
    if csv == ""
        return out
    endif
    int len = StringUtil.GetLength(csv)
    int idx = 0
    int start = 0
    int i = 0
    while i < len
        if StringUtil.GetNthChar(csv, i) == ","
            if idx < 64
                out[idx] = StringUtil.Substring(csv, start, i - start)
                idx += 1
            endif
            start = i + 1
        endif
        i += 1
    endwhile
    if idx < 64
        out[idx] = StringUtil.Substring(csv, start, len - start)
    endif
    return out
endfunction

;Papyrus has no str->int: parse ASCII digits, optional leading '-'.
int function ParseInt(string s) global
    int len = StringUtil.GetLength(s)
    if len == 0
        return 0
    endif
    int neg = 0
    int i = 0
    if StringUtil.GetNthChar(s, 0) == "-"
        neg = 1
        i = 1
    endif
    int val = 0
    while i < len
        int b = StringUtil.AsOrd(StringUtil.GetNthChar(s, i))
        if b >= 48 && b <= 57
            val = val * 10 + (b - 48)
        endif
        i += 1
    endwhile
    if neg == 1
        return -val
    endif
    return val
endfunction

;Minimal JSON string escaping for page payloads (the first place this framework
;carries arbitrary strings - item/NPC names). StringUtil works in bytes; UTF-8
;multi-byte sequences (negative AsOrd bytes) pass through untouched and stay valid.
string function JsonEscape(string s) global
    int len = StringUtil.GetLength(s)
    if len == 0
        return ""
    endif
    string out = ""
    int i = 0
    while i < len
        string ch = StringUtil.GetNthChar(s, i)
        int b = StringUtil.AsOrd(ch)
        if b == 34 ; "
            out += "\\\""
        elseif b == 92 ; \
            out += "\\\\"
        elseif b >= 32 && b < 127
            out += ch
        elseif b < 0
            out += ch ; UTF-8 lead/continuation bytes (signed)
        else
            out += " " ; control bytes -> space
        endif
        i += 1
    endwhile
    return out
endfunction

;42-byte visual line wrap without cutting a multi-byte character (moved from
;bindc_Util.Show - the UIExtensions list backend still has no heading line).
int function Utf8SafeChunkLength(string text, int pos, int maxBytes, int totalLen) global
    if pos + maxBytes >= totalLen
        return totalLen - pos
    endif
    int cut = pos + maxBytes
    while cut > pos && IsUtf8ContinuationByte(text, cut)
        cut -= 1
    endwhile
    if cut <= pos
        return maxBytes
    endif
    return cut - pos
endfunction

bool function IsUtf8ContinuationByte(string text, int index) global
    int b = StringUtil.AsOrd(StringUtil.GetNthChar(text, index))
    return (b >= -128 && b <= -65) || (b >= 128 && b <= 191)
endfunction

