Scriptname lpMenusTest extends Quest
{Generic framework test driver. NOT Start Game Enabled - run it from the console:

    StartQuest lpMenusTest

It walks every menu kind through BOTH backends (flips PreferMagelight itself and
restores the previous preference at the end). StopQuest is automatic at the end,
so StartQuest can re-run it.}

Event OnStart()
    int prev = StorageUtil.GetIntValue(none, "lpMenus_prefer_ml", 0)
    debug.MessageBox("PalmMenus test - Magelight host ready: " + lpMenus.HostReady() + " - preference was: " + prev)
    TestAll(true)
    TestAll(false)
    lpMenus.PreferMagelight(prev == 1)
    debug.MessageBox("PalmMenus test suite finished - preference restored")
    Stop()
EndEvent

function TestAll(bool useMagelight)
    lpMenus.PreferMagelight(useMagelight)
    string label = "UIEXTENSIONS"
    if useMagelight
        label = "MAGELIGHT"
    endif
    if useMagelight && !lpMenus.HostReady()
        debug.MessageBox(label + " - SKIPPED (host not ready)")
        return
    endif

    ;---- list / confirm ----
    int pick = lpMenus.List("List test - " + label + StringOf(50), TestEntries())
    debug.MessageBox(label + " list picked index: " + pick + " (cancel = -1)" + Diag())

    string c1 = lpMenus.Confirm("Confirm CSV test - " + label + ": pick a color", "Red, Green, Blue")
    debug.MessageBox(label + " confirm csv result: '" + c1 + "'" + Diag())

    string c2 = lpMenus.ConfirmArr("Confirm ARRAY test - " + label + " - this question is deliberately long so that it must wrap onto a second line on the fallback backend", ConfirmButtons())
    debug.MessageBox(label + " confirm arr result: '" + c2 + "'" + Diag())

    ;---- wheel (one-shot) ----
    int w = lpMenus.ShowWheel("Wheel 0", true, "Wheel 1", true, "Wheel 2 OFF", false, "Wheel 3", true, "Wheel 4 OFF", false, "", false, "Wheel 6", true, "Wheel 7", true)
    debug.MessageBox(label + " wheel picked slot: " + w + " (2 and 4 were disabled)" + Diag())

    ;---- text entry ----
    string t = lpMenus.Text("Text test - " + label, "he said \"hi\" and typed 100% \\ backslash")
    debug.MessageBox(label + " text result: '" + t + "'" + Diag())

    ;---- message box (confirm-layout card on magelight, native box on fallback) ----
    lpMenus.MessageBox("Message box test - " + label + ". This is modal - only OK exits.")
endfunction

string function Diag()
    string s = " [backend used: " + lpMenus.GetLastBackend()
    string e = lpMenus.GetLastOpenError()
    if e != ""
        s += " | magelight open error: " + e
    endif
    return s + "]"
endfunction

string function StringOf(int n)
    return " Long body line one to exercise the 42-byte wrap on the fallback backend, and a second sentence for the next wrapped line: " + n
endfunction

string[] function TestEntries()
    string[] arr = new String[5]
    arr[0] = "First entry"
    arr[1] = "Second entry - a much longer label to check wrapping and scrolling"
    arr[2] = "Third entry"
    arr[3] = ""
    arr[4] = "Fifth entry (note the blank fourth)"
    return arr
endfunction

string[] function ConfirmButtons()
    string[] arr = new String[4]
    arr[0] = "Apple"
    arr[1] = ""
    arr[2] = "Banana"
    arr[3] = "Cherry - with a very long label that should still be one button on the magelight backend"
    return arr
endfunction
