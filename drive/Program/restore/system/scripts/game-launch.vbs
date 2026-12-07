' ============================================================
'  RetroBat -> "how to play" launch wrapper (Claude, 2026-10-17)
'  Sits between EmulationStation and emulatorLauncher.exe for
'  Flash, ScummVM and PC games, the same way wiiu-launch.vbs
'  does for the Wii U.
'
'  Before the game starts it shows a short "how this game
'  plays" screen (_Wizard\Program\scripts\ControllerChooser.ps1
'  with -System): made for mouse and keyboard, how the
'  controller works in it (the couch mouse, the game's own key
'  layout), and PLAY or Back. Steven, 2026-10-17: "a window
'  saying this game is for mouse and keyboard, however custom
'  controller bindings have been set up ... with a back button".
'
'  SAFE BY DESIGN: if PowerShell or the chooser is missing, or
'  anything goes wrong, the game launches exactly as RetroBat
'  would have launched it. Only Back stops a launch.
'
'  Put in RetroBat's launch commands by Fix-Portability.ps1
'  (job 1c), which also puts it back after a RetroBat update.
'  Switch it off with  howtoplay = off  in
'  _Wizard\Settings\features.ini.
'
'  NO DRIVE LETTERS. Must stay at <RetroBat>\system\scripts\.
' ============================================================
Option Explicit

Dim fso, sh, scriptDir, ROOT, LAUNCHER, CHOOSER, PSEXE
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh  = CreateObject("WScript.Shell")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
ROOT      = fso.GetParentFolderName(fso.GetParentFolderName(scriptDir))
LAUNCHER  = fso.BuildPath(ROOT, "emulationstation\emulatorLauncher.exe")
CHOOSER   = fso.BuildPath(ROOT, "_Wizard\Program\scripts\ControllerChooser.ps1")
PSEXE     = sh.ExpandEnvironmentStrings("%SystemRoot%") & "\System32\WindowsPowerShell\v1.0\powershell.exe"

If Not fso.FileExists(LAUNCHER) Then
    MsgBox "RetroBat's launcher could not be found:" & vbCrLf & vbCrLf & LAUNCHER, _
           vbExclamation, "RetroBat - launch failed"
    WScript.Quit 1
End If

Dim args, i, rom, sys, cmd, code, hasState
Set args = WScript.Arguments

rom = "": sys = "": hasState = False
For i = 0 To args.Count - 1
    If LCase(args(i)) = "-state_file" Then hasState = True
    If i < args.Count - 1 Then
        If LCase(args(i)) = "-rom" Then rom = args(i + 1)
        If LCase(args(i)) = "-system" Then sys = args(i + 1)
    End If
Next

' --- a game series (2026-12-05): pick the version first -----
'     _Wizard\Settings\game-series.ini lists series; when the game
'     started is a series' "show" game, SeriesPicker.ps1 asks which
'     version, and that one is started instead. B there = nothing
'     starts. Anything missing or failing = the game starts as it is.
Dim SERIESINI, PICKER, PICKF, sname, pcode, newRom
SERIESINI = fso.BuildPath(ROOT, "_Wizard\Settings\game-series.ini")
PICKER    = fso.BuildPath(ROOT, "_Wizard\Program\scripts\SeriesPicker.ps1")
PICKF     = fso.BuildPath(ROOT, "_Wizard\Cache\series-pick.txt")
If rom <> "" And Not hasState And fso.FileExists(SERIESINI) And fso.FileExists(PICKER) And fso.FileExists(PSEXE) Then
    sname = SeriesFor(rom)
    If sname <> "" Then
        On Error Resume Next
        If fso.FileExists(PICKF) Then fso.DeleteFile PICKF, True
        pcode = sh.Run("""" & PSEXE & """ -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & _
                       PICKER & """ -Root """ & ROOT & """ -Series """ & sname & """ -Rom """ & rom & """", 0, True)
        If Err.Number <> 0 Then pcode = 30
        Err.Clear
        If pcode = 40 Then WScript.Quit 0
        If pcode = 0 And fso.FileExists(PICKF) Then
            newRom = Trim(ReadUtf8(PICKF))
            If newRom <> "" And fso.FileExists(newRom) Then rom = newRom
        End If
        On Error GoTo 0
    End If
End If

' --- show how it plays, and wait ----------------------------
'     Not when resuming a save: that is somebody who has played.
If fso.FileExists(CHOOSER) And fso.FileExists(PSEXE) And rom <> "" And sys <> "" And Not hasState Then
    On Error Resume Next
    code = sh.Run("""" & PSEXE & """ -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & _
                  CHOOSER & """ -Root """ & ROOT & """ -System """ & sys & """ -Rom """ & rom & """", 0, True)
    If Err.Number <> 0 Then code = 30
    On Error GoTo 0
    If code = 40 Then WScript.Quit 0
End If

' --- launch, exactly as RetroBat would ----------------------
cmd = """" & LAUNCHER & """"
For i = 0 To args.Count - 1
    If i > 0 Then
        If LCase(args(i - 1)) = "-rom" Then
            cmd = cmd & " """ & rom & """"     ' the picked version (the same rom when nothing was picked)
        Else
            cmd = cmd & " """ & args(i) & """"
        End If
    Else
        cmd = cmd & " """ & args(i) & """"
    End If
Next
WScript.Quit sh.Run(cmd, 1, True)

' --- helpers (2026-12-05) ------------------------------------
Function ReadUtf8(path)
    Dim st, txt
    txt = ""
    On Error Resume Next
    Set st = CreateObject("ADODB.Stream")
    st.Type = 2
    st.Charset = "utf-8"
    st.Open
    st.LoadFromFile path
    txt = st.ReadText
    st.Close
    On Error GoTo 0
    If Len(txt) > 0 Then
        If AscW(Left(txt, 1)) = &HFEFF Then txt = Mid(txt, 2)
    End If
    ReadUtf8 = txt
End Function

' The series a game is the "show" game of, or "". romPath is a full
' path; game-series.ini names games as <shelf>/<file>.
Function SeriesFor(romPath)
    Dim r, p, rel, text, lines, ln, t, sec, eq, k, v, shows, firsts, key
    SeriesFor = ""
    r = Replace(romPath, "/", "\")
    p = InStrRev(LCase(r), "\roms\")
    If p = 0 Then Exit Function
    rel = LCase(Replace(Mid(r, p + 6), "\", "/"))
    Set shows = CreateObject("Scripting.Dictionary")
    Set firsts = CreateObject("Scripting.Dictionary")
    text = ReadUtf8(SERIESINI)
    lines = Split(Replace(text, vbCr, ""), vbLf)
    sec = ""
    For Each ln In lines
        t = Trim(ln)
        If Len(t) > 2 And Left(t, 1) = "[" And Right(t, 1) = "]" Then
            sec = Trim(Mid(t, 2, Len(t) - 2))
        ElseIf sec <> "" And Len(t) > 0 Then
            If Left(t, 1) <> ";" And Left(t, 1) <> "#" Then
                eq = InStr(t, "=")
                If eq > 1 Then
                    k = LCase(Trim(Left(t, eq - 1)))
                    v = LCase(Replace(Trim(Mid(t, eq + 1)), "\", "/"))
                    If k = "show" Then shows(sec) = v
                    If k = "game" And Not firsts.Exists(sec) Then firsts(sec) = v
                End If
            End If
        End If
    Next
    For Each key In firsts.Keys
        If Not shows.Exists(key) Then shows(key) = firsts(key)
    Next
    For Each key In shows.Keys
        If shows(key) = rel Then
            SeriesFor = key
            Exit Function
        End If
    Next
End Function
