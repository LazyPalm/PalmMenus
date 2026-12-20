Scriptname lpWheelMenu extends Quest
{Wheel menu object: fixed 8 slots (0-7). AddEntryItem(slot, label, icon, action)
with empty label = disabled/empty slot. GetResultInt returns the chosen slot
index, -1 on cancel/failure. Magelight backend renders the 8 slots as a button
cross around a close center on the shared view; the UIExt backend delegates to
UIWheelMenu setting BOTH optionText (center hover) and optionLabelText (text on
the slice).}

int SENTINEL = -999

string[] slotLabels
string[] slotIcons
string[] slotActions
int result
int session
int view
bool modal
bool modeLost
bool acked

function Begin()
    slotLabels = new String[8]
    slotIcons = new String[8]
    slotActions = new String[8]
    result = -1
    modal = false
endfunction

;Modal wheels re-show after a cancel/close until a slot is chosen.
function SetModal(bool on)
    modal = on
endfunction

;'action' is a reserved identifier (ObjectReference.Action), so the parameter is actText.
function AddEntryItem(int slot, string label, string icon = "", string actText = "")
    if slot < 0 || slot > 7
        return
    endif
    slotLabels[slot] = label
    slotIcons[slot] = icon
    slotActions[slot] = actText
endfunction

function OpenMenu()
    lpMenus.MenuOpened()
    bool repeat = true
    while repeat
        repeat = false
        result = -1
        lpMenus.SetLastOpenError("")
        if lpMenus.NativeDialogueOpen()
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
            if modal && result < 0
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

string function GetResultLabel()
    if result >= 0 && result <= 7 && slotLabels
        return slotLabels[result]
    endif
    return ""
endfunction

;---- UIExtensions backend ----

function OpenUIExt()
    UIWheelMenu wm = UIExtensions.GetMenu("UIWheelMenu") as UIWheelMenu
    if !wm
        result = -1
        return
    endif
    int i = 0
    while i < 8
        if slotLabels[i] != ""
            ;optionText = the center/hover label, optionLabelText = the text drawn
            ;on the slice itself (pattern from bindc_Slavery.AddWheelMenuOption -
            ;setting only optionText leaves the slices blank until hovered)
            wm.SetPropertyIndexString("optionText", i, slotLabels[i])
            wm.SetPropertyIndexString("optionLabelText", i, slotLabels[i])
            if slotIcons[i] != ""
                wm.SetPropertyIndexString("optionIcon", i, slotIcons[i])
            endif
            wm.SetPropertyIndexBool("optionEnabled", i, true)
        endif
        i += 1
    endwhile
    int r = wm.OpenMenu()
    if r >= 0 && r <= 7
        result = r
    else
        result = -1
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
    string tok = "lpw" + session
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
    if result < 0
        result = -1
    endif
    return true
endfunction

string function BuildPayload()
    string s = "{\"mode\":\"wheel\",\"title\":\"\",\"slots\":["
    int i = 0
    while i < 8
        if i > 0
            s += ","
        endif
        s += "{\"l\":\"" + lpMenus.JsonEscape(slotLabels[i]) + "\",\"a\":\"" + lpMenus.JsonEscape(slotActions[i]) + "\"}"
        i += 1
    endwhile
    s += "],\"session\":\"lpw" + session + "\",\"modal\":" + (modal as int)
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
    if tok != "lpw" + session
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
