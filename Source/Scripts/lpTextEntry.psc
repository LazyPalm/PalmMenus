Scriptname lpTextEntry extends Quest
{Text entry object (UITextEntryMenu-shaped). SetText(prompt) + SetInitial(value),
OpenMenu() blocks, GetResultInt 1 = committed / -1 = cancelled, GetResultString =
the typed value (may be ""). UIExt backend delegates to UITextEntryMenu;
Magelight backend renders an input field on the shared view; the value travels
whole after the first separator, so it may itself contain any character.}

int SENTINEL = -999

string promptText
string initialValue
int result
string resultString
int session
int view
bool modal
bool modeLost
bool acked

function Begin()
    promptText = ""
    initialValue = ""
    result = SENTINEL
    resultString = ""
    modal = false
endfunction

;Modal entry loops until committed (an empty commit counts - the user chose OK).
function SetModal(bool on)
    modal = on
endfunction

function SetText(string t)
    promptText = t
endfunction

function SetInitial(string t)
    initialValue = t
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
    UITextEntryMenu t = UIExtensions.GetMenu("UITextEntryMenu") as UITextEntryMenu
    if !t
        result = -1
        return
    endif
    if initialValue != ""
        t.SetPropertyString("text", initialValue)
    endif
    int r = t.OpenMenu()
    if r == 1
        result = 1
        resultString = t.GetResultString()
    else
        result = -1
        resultString = ""
    endif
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
    ;push hidden, reveal only after the page acks this session (see lpListMenu)
    Magelight.Call(view, "showPage", BuildPayload())
    result = SENTINEL
    modeLost = false
    string tok = "lpt" + session
    int beat = 0
    int reacquire = 0
    while result == SENTINEL
        Utility.Wait(0.15)
        if modeLost
            ;the host owns Escape - restore view+mode in the same beat, page untouched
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
            if beat == 4 || beat == 8 || beat == 12 || beat == 16 || beat == 24
                Magelight.Call(view, "showPage", BuildPayload())
            endif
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
                    modeLost = modal
                    if !modal
                        result = -1
                    endif
                elseif !shown && beat > 40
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
    return true
endfunction

string function BuildPayload()
    return "{\"mode\":\"text\",\"title\":\"" + lpMenus.JsonEscape(promptText) + \
        "\",\"initial\":\"" + lpMenus.JsonEscape(initialValue) + "\",\"session\":\"lpt" + session + "\",\"modal\":" + (modal as int) + "}"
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
    if tok != "lpt" + session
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
        resultString = ""
        return
    endif
    int pbar = StringUtil.Find(payload, "|")
    if pbar < 0
        return
    endif
    string kind = StringUtil.Substring(payload, 0, pbar)
    if kind == "text"
        result = 1
        resultString = StringUtil.Substring(payload, pbar + 1, StringUtil.GetLength(payload) - pbar - 1)
    endif
endfunction
