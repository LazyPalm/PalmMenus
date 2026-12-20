Scriptname lpListMenu extends Quest
{List menu object (UIListMenu-shaped). Begin() resets the session; entries are
plain choices. The body/title is NOT a choice: on the Magelight page it renders
as a heading; on the UIExtensions backend it is wrapped into the first lines of
the entry list (UIListMenu has no heading) and clicking those lines re-shows the
menu until a real entry or a cancel happens - the loop pattern from
bindc_Util.Show. Result index/string refer to the entry list only, identical on
both backends.}

int SENTINEL = -999
int MAX_ENTRIES = 128

string[] entries
int entryCount
string title
int result
string resultString
int session
int view
bool modal
bool confirmStyle
bool modeLost
bool acked

function Begin()
    entries = new String[128]
    entryCount = 0
    title = ""
    result = SENTINEL
    resultString = ""
    modal = false
    confirmStyle = false
endfunction

;Confirm-style render on the Magelight page: narrow vertical card like a classic
;dialog. Plain lists render as the wide panel. No effect on the UIExt backend.
function SetConfirmStyle(bool on)
    confirmStyle = on
endfunction

;Modal menus re-show after a cancel/close until a real selection is made -
;matching bindc_Util.Show/ConfirmBox's classic re-loop behavior.
function SetModal(bool on)
    modal = on
endfunction

function SetTitle(string t)
    title = t
endfunction

function AddEntryItem(string s)
    if entryCount < MAX_ENTRIES
        entries[entryCount] = s
        entryCount += 1
    endif
endfunction

function AddEntryItems(string[] arr)
    if arr
        int i = 0
        while i < arr.Length
            AddEntryItem(arr[i])
            i += 1
        endwhile
    endif
endfunction

int function GetEntryCount()
    return entryCount
endfunction

function OpenMenu()
    lpMenus.MenuOpened()
    bool repeat = true
    while repeat
        repeat = false
        result = SENTINEL
        resultString = ""
        lpMenus.SetLastOpenError("")
        if lpMenus.NativeDialogueOpen()
            result = -1
            lpMenus.SetLastBackend("none (dialogue open)")
        else
            bool opened = false
            if lpMenus.MagelightUsable()
                opened = OpenMagelight()
            endif
            if !opened
                lpMenus.SetLastBackend("uiextensions")
                OpenUIExt()
            else
                lpMenus.SetLastBackend("magelight")
            endif
            if modal && result == -1
                ;modal: cancelled - settle the close, then re-show
                repeat = true
                Utility.Wait(0.25)
            endif
        endif
    endwhile
    lpMenus.MenuClosed()
endfunction

int function GetResultInt()
    return result
endfunction

string function GetResultString()
    return resultString
endfunction

;---- UIExtensions backend ----

function OpenUIExt()
    result = SENTINEL
    int guard = 0
    while result == SENTINEL
        UIListMenu lm = UIExtensions.GetMenu("UIListMenu") as UIListMenu
        int titleLines = WrapTitleInto(lm)
        int added = entryCount ;UIListMenu's own table is 128 too, same ceiling
        int i = 0
        while i < added
            lm.AddEntryItem(entries[i])
            i += 1
        endwhile
        lm.OpenMenu()
        int r = lm.GetResultInt()
        if r < 0
            result = -1
            resultString = ""
        elseif r < titleLines
            ;a wrapped body line was clicked - not a choice, re-show
            guard += 1
            if guard > 30
                result = -1
                resultString = ""
            endif
        else
            result = r - titleLines
            if result >= added
                result = added - 1
            endif
            if result >= 0
                resultString = entries[result]
            endif
        endif
    endwhile
endfunction

int function WrapTitleInto(UIListMenu lm)
    if title == ""
        return 0
    endif
    int lines = 0
    int pos = 0
    int strlen = StringUtil.GetLength(title)
    while pos < strlen
        int chunkLen = lpMenus.Utf8SafeChunkLength(title, pos, 42, strlen)
        lm.AddEntryItem(StringUtil.Substring(title, pos, chunkLen))
        pos += chunkLen
        lines += 1
    endwhile
    return lines
endfunction

;---- Magelight backend ----

bool function OpenMagelight()
    view = lpMenus.EnsureView()
    if view == 0
        lpMenus.SetLastOpenError("view unavailable - " + Magelight.GetLastError(lpMenus.ModId()))
        return false
    endif
    RegisterForModEvent("Magelight_JSResult", "OnMlResult")
    RegisterForModEvent("Magelight_UIModeExited", "OnMlUIExit")
    session += 1
    acked = false
    bool shown = false
    ;Push while the view is still hidden, and only reveal it once the page has
    ;echoed this session back (acked): the player never sees the empty shell or
    ;the previous session's layout mid-swap. Boot timing covered by re-pushes;
    ;if the page never acks, fall back instead of hanging.
    Magelight.Call(view, "showPage", BuildPayload())
    result = SENTINEL
    modeLost = false
    string tok = "lpl" + session
    int beat = 0
    int reacquire = 0
    while result == SENTINEL
        Utility.Wait(0.15)
        if modeLost
            ;the host owns Escape and always leaves UI mode on it - restore view and
            ;mode in the same beat; the page itself is untouched (no re-render, no
            ;session change), so the menu visually just stays put
            Magelight.ShowView(view, true)
            if Magelight.RequestUIMode(view, false)
                modeLost = false
                reacquire = 0
            else
                reacquire += 1
                if reacquire > 10 || Magelight.FindView(lpMenus.ModId(), lpMenus.ViewName()) == 0
                    result = -1
                endif
            endif
        else
            beat += 1
            ;the page can boot slower than the initial push - keep re-pushing until
            ;it acks; same-session re-pushes are page-side no-ops
            if beat == 4 || beat == 8 || beat == 12 || beat == 16 || beat == 24
                Magelight.Call(view, "showPage", BuildPayload())
            endif
            ;echo form: renderedSession + '||' + pending, pulled and cleared in one Eval
            Magelight.EvalAsync(view, "(window.__r = String((window.__lpSession === undefined ? '' : String(window.__lpSession)) + '||' + String(window.__pending || '')), window.__pending = '', window.__r)", tok)
            if lpMenus.DiagPending()
                lpMenus.ClearDiag()
                lpMenus.DiagIssue(view)
            endif
            if Magelight.FindView(lpMenus.ModId(), lpMenus.ViewName()) == 0
                result = -1
            endif
            if result == SENTINEL
                if !shown && acked
                    Magelight.ShowView(view, true)
                    bool acquired = false
                    int attempt = 0
                    while attempt < 4 && !acquired
                        acquired = Magelight.RequestUIMode(view, false)
                        if !acquired
                            Utility.Wait(0.6)
                        endif
                        attempt += 1
                    endwhile
                    if !acquired
                        lpMenus.SetLastOpenError("UI mode refused - " + Magelight.GetLastError(lpMenus.ModId()))
                        Magelight.ShowView(view, false)
                        return false
                    endif
                    shown = true
                elseif shown && beat > 2 && Magelight.GetUIModeView() != view
                    ;backup path if the UIModeExited event was missed
                    modeLost = modal
                    if !modal
                        result = -1
                    endif
                elseif !shown && beat > 40
                    ;page never confirmed the payload - bail to the UIExt backend
                    lpMenus.SetLastOpenError("page never acked payload")
                    return false
                endif
            endif
        endif
    endwhile
    if modal && result == -1
        ;stay painted - the modal loop re-acquires right away, no blank flash
        lpMenus.CloseView(view, false)
    else
        lpMenus.CloseView(view, true)
    endif
    if result >= 0
        if result >= entryCount
            result = entryCount - 1
        endif
        if result >= 0
            resultString = entries[result]
        endif
    endif
    return true
endfunction

string function BuildPayload()
    string mode = "list"
    if confirmStyle
        mode = "confirm"
    endif
    string s = "{\"mode\":\"" + mode + "\",\"title\":\"" + lpMenus.JsonEscape(title) + "\",\"items\":["
    int i = 0
    while i < entryCount
        if i > 0
            s += ","
        endif
        s += "\"" + lpMenus.JsonEscape(entries[i]) + "\""
        i += 1
    endwhile
    s += "],\"session\":\"lpl" + session + "\",\"modal\":" + (modal as int)
    return s + "}"
endfunction

Event OnMlResult(string eventName, string strArg, float numArg, Form sender)
    int bar = StringUtil.Find(strArg, "|")
    if bar < 0
        return
    endif
    string tok = StringUtil.Substring(strArg, 0, bar)
    if tok == "lpdiag"
        lpMenus.WriteLog("page diag: " + StringUtil.Substring(strArg, bar + 1, StringUtil.GetLength(strArg) - bar - 1))
        return
    endif
    if tok != "lpl" + session
        return
    endif
    string rest = StringUtil.Substring(strArg, bar + 1, StringUtil.GetLength(strArg) - bar - 1)
    int dbar = StringUtil.Find(rest, "||")
    if dbar >= 0
        string ack = StringUtil.Substring(rest, 0, dbar)
        if ack == tok
            acked = true
        endif
        string pend = StringUtil.Substring(rest, dbar + 2, StringUtil.GetLength(rest) - dbar - 2)
        if pend != ""
            ApplyPayload(pend)
        endif
    else
        ApplyPayload(rest)
    endif
EndEvent

Event OnMlUIExit(string eventName, string strArg, float numArg, Form sender)
    if (numArg as int) == view && result == SENTINEL
        if modal
            ;host left UI mode (Escape) - try to re-acquire in-loop, keep the page as is
            modeLost = true
        else
            result = -1
        endif
    endif
EndEvent

function ApplyPayload(string payload)
    if payload == ""
        return
    endif
    if payload == "close"
        result = -1
        return
    endif
    int pbar = StringUtil.Find(payload, "|")
    if pbar < 0
        return
    endif
    string kind = StringUtil.Substring(payload, 0, pbar)
    if kind == "pick"
        string rest = StringUtil.Substring(payload, pbar + 1, StringUtil.GetLength(payload) - pbar - 1)
        result = lpMenus.ParseInt(rest)
    endif
endfunction
