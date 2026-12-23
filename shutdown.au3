#AutoIt3Wrapper_UseX64=y
#AutoIt3Wrapper_UseUpx=n
#AutoIt3Wrapper_Res_CompanyName=Fabricio Zambroni
#AutoIt3Wrapper_Res_Fileversion=5.0.0.1
#AutoIt3Wrapper_Res_ProductVersion=5.0.0.1
#AutoIt3Wrapper_Res_LegalCopyright=Copyright © 2026 Fabricio Zambroni
#AutoIt3Wrapper_Icon=shutdown.ico
#AutoIt3Wrapper_Res_Description=Shutdown
#AutoIt3Wrapper_Res_ProductName=Shutdown
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\Shutdown\shutdown.ico
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\Shutdown\beep-01a.wav
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\Shutdown\beep-07.wav
#AutoIt3Wrapper_Res_File_Add=E:\GitHub\Shutdown\Updater.exe
#AutoIt3Wrapper_Run_After=E:\GitHub\Shutdown\FileUpdate.exe

#include <ButtonConstants.au3>
#include <ComboConstants.au3>
#include <GUIConstantsEx.au3>
#include <StaticConstants.au3>
#include <WindowsConstants.au3>
#include <Date.au3>
#include <MsgBoxConstants.au3>
#include <TrayConstants.au3>
#include <FontConstants.au3>
#include <Array.au3>
#include <GDIPlus.au3>
#include <File.au3>
#include <ListBoxConstants.au3>
#include <EditConstants.au3>
#include <GuiStatusBar.au3>
#include <Constants.au3>
#include <Misc.au3>
#include <ProgressConstants.au3>
#include <String.au3>
#include <InetConstants.au3>
#include "Updater_lib.au3"

Opt("TrayIconHide", 1)
Opt("TrayAutoPause", 0)
Opt("TrayMenuMode", 3)
Opt("MouseCoordMode", 1)   ; Absolute screen coordinates (multi-monitor)
Opt("GUICloseOnESC", 0)    ; Esc must never close the app while a timer is running

; =============================================================================
; SINGLE INSTANCE  (lock is acquired before any update, extraction or UI work)
; Names are fixed across versions and executable names, within this Windows session.
; =============================================================================
Global Const $g_sInstanceMutex = "Local\ShutdownPRJ.SingleInstance.6A0A84D2"
Global Const $g_sRestoreEvent = "Local\ShutdownPRJ.RestoreWindow.6A0A84D2"
Global $g_hInstanceMutex = 0
Global $g_hRestoreEvent = 0
_CheckSingleInstance()

; Skip automatic update checks when running the .au3 directly from SciTE/dev mode.
If Not StringInStr(StringLower(@ScriptName), ".au3") Then
	_CheckGitHubUpdate(False)
EndIf

Global $g_sIcoPath = @TempDir & "\Shutdown.ico"
FileInstall("shutdown.ico", $g_sIcoPath, 1)
Global $g_sWav01a = @TempDir & "\beep-01a.wav"
FileInstall("beep-01a.wav", $g_sWav01a, 1)
Global $g_sWav07 = @TempDir & "\beep-07.wav"
FileInstall("beep-07.wav", $g_sWav07, 1)

; =============================================================================
; CONSTANTS
; =============================================================================
Global Const $REG = "HKEY_CURRENT_USER\Software\ShutdownPRJ\"

; Palette (0xRRGGBB)
Global Const $C_NAVY = 0x0B1F3A
Global Const $C_PANEL = 0x0F1E36
Global Const $C_ACCENT = 0x5CE1FF
Global Const $C_AMBER = 0xFFC857
Global Const $C_WHITE = 0xFFFFFF
Global Const $C_BLUE = 0x1F5FA8
Global Const $C_GREEN = 0x2E7D32
Global Const $C_RED = 0xC62828
Global Const $C_ORANGE = 0xE65100
Global Const $C_MUTED = 0x5F6B7A
Global Const $C_LIGHT = 0xA9C4E8

Global Const $TOAST_W = 380
Global Const $TOAST_H = 132

; Action table (index = position in the combo box)
Global $g_aActionName[8] = ["Shut down", "Restart", "Hibernate", "Sleep", "Log off", "Lock screen", "Close this app", "Stop timer only (do nothing)"]
Global $g_aActionShort[8] = ["Shut down", "Restart", "Hibernate", "Sleep", "Log off", "Lock", "Close app", "Stop only"]
Global $g_aActionTitle[8] = ["This device will shut down soon...", "This device will restart soon...", "This device will hibernate soon...", "This device will go to sleep soon...", _
		"You will be logged off soon...", "This device will lock soon...", "This application will close soon...", "The timer will end soon..."]
Global $g_aActionDesc[8] = ["The computer powers off.", "The computer restarts.", "The computer hibernates. Your session is saved to disk.", "The computer goes to sleep and resumes quickly.", _
		"You are signed out of Windows.", "Windows is locked. Your programs keep running.", "Only this application closes. The PC stays on.", "Nothing happens. The countdown simply ends."]

; Keep-awake methods
Global $g_aAwakeName[5] = ["Off", "Block sleep only (no input)", "Micro cursor nudge (invisible)", "Key tap F15 (invisible)", "Random cursor move"]
Global $g_aAwakeDesc[5] = ["Off: Windows may sleep, dim or lock as usual.", _
		"Tells Windows the PC is busy so it will not sleep or turn the screen off. No mouse or keyboard input is simulated, so chat apps may still show you as away.", _
		"When you are idle, the cursor makes a tiny back-and-forth move you will not notice. Counts as real activity for chat apps and screen savers.", _
		"When you are idle, the F15 key is tapped. It does nothing in most programs and the cursor stays still. Counts as real activity.", _
		"When you are idle, the cursor glides to a random spot on the active screen. Counts as real activity."]

; =============================================================================
; GLOBAL STATE
; =============================================================================
Global $g_iStart = 0
Global $g_sEndDate = ""
Global $g_iTotalSeconds = 1
Global $g_hTick = TimerInit()
Global $g_iVisual = -1          ; -1 unknown, 0 calm, 1 warning, 2 final flash
Global $g_bFlash = False
Global $g_iSecBuff = -1
Global $g_sHMSLast = ""
Global $g_sPreviewLast = ""
Global $g_sTitleLast = ""
Global $g_sStatusLast = ""
Global $g_sActivityLast = ""
Global $g_sAwakeState = "Off"

; Activity tracking (keyboard AND mouse, via GetLastInputInfo)
Global $g_hIdle = TimerInit()
Global $g_iKnownInputTick = 0
Global $g_aLastPos[2] = [0, 0]
Global $g_sLastInputKind = "none yet"
Global $g_hNudgeStamp = 0
Global $g_iNudges = 0
Global $g_bExecApplied = False
Global $g_tLII = DllStructCreate("uint cbSize;dword dwTime")
DllStructSetData($g_tLII, "cbSize", DllStructGetSize($g_tLII))

; Cached settings (refreshed by _SyncSettings from the controls)
Global $g_iAwakeMode = 0
Global $g_iIdleSec = 30
Global $g_iNudgePx = 5
Global $g_iMoveSpeed = 20
Global $g_iWarnSec = 60
Global $g_bAlways = False
Global $g_bForce = True
Global $g_bTray = False
Global $g_bToastOn = True
Global $g_bSound = True

; Toast (floating warning)
Global $g_hToast = 0
Global $g_idToastPic = 0
Global $g_idToastIcon = 0
Global $g_idToastClose = 0
Global $g_idToastSnooze = 0
Global $g_idToastCancel = 0
Global $g_bToastVisible = False
Global $g_bToastDismissed = False

; Lists
Global $g_sHourList = _BuildNumList(0, 23, "%02d")
Global $g_sMinList = _BuildNumList(0, 59, "%02d")
Global Const $RECENT_HINT = "Recent..."

; Loop work variables (declared here because code after the main loop never runs)
Global $g_aMsg = 0
Global $g_nMsg = 0
Global $g_iTrayMsg = 0

; =============================================================================
; INITIALISATION
; =============================================================================
_LogInfo("App started. Version=" & FileGetVersion(@ScriptFullPath))

_GDIPlus_Startup()
Global $g_hImageIcon = _GDIPlus_ImageLoadFromFile($g_sIcoPath)
_CreateToast()

; =============================================================================
; MAIN WINDOW  (420 x 480)
; =============================================================================
Global $Form_Main = GUICreate("Shutdown", 420, 480, -1, -1)
GUISetFont(9, 400, 0, "Segoe UI")

; --- Header band (four labels, none overlapping) ---
Global $Lbl_Title = GUICtrlCreateLabel("  Shutdown", 0, 0, 230, 34, $SS_CENTERIMAGE)
GUICtrlSetFont(-1, 18, 700, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_WHITE)
GUICtrlSetBkColor(-1, $C_NAVY)
Global $Lbl_Sub = GUICtrlCreateLabel("  Timer, power actions and keep-awake", 0, 34, 230, 24, $SS_CENTERIMAGE)
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_LIGHT)
GUICtrlSetBkColor(-1, $C_NAVY)
Global $Lbl_ChipState = GUICtrlCreateLabel("READY", 230, 0, 190, 34, BitOR($SS_CENTER, $SS_CENTERIMAGE))
GUICtrlSetFont(-1, 13, 700, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_WHITE)
GUICtrlSetBkColor(-1, $C_BLUE)
Global $Lbl_ChipInfo = GUICtrlCreateLabel("", 230, 34, 190, 24, BitOR($SS_CENTER, $SS_CENTERIMAGE))
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_WHITE)
GUICtrlSetBkColor(-1, $C_BLUE)

; --- Tabs ---
Global $Tab_Ctl = GUICtrlCreateTab(10, 68, 400, 354)

; ============================ TAB 1: TIMER ===================================
Global $Tab_Timer = GUICtrlCreateTabItem("Timer")

GUICtrlCreateLabel("When the timer ends:", 24, 104, 124, 18)
Global $Combo_Action = GUICtrlCreateCombo("", 150, 100, 250, 24, $CBS_DROPDOWNLIST)
Global $Lbl_ActionDesc = GUICtrlCreateLabel("", 24, 128, 376, 16)
GUICtrlSetFont(-1, 8, 400, 2, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)

Global $Radio_FixedTime = GUICtrlCreateRadio("At a specific time", 24, 154, 130, 18)
Global $Radio_Duration = GUICtrlCreateRadio("After a duration", 170, 154, 130, 18)

Global $Lbl_H = GUICtrlCreateLabel("Hour", 24, 178, 74, 14)
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)
Global $Lbl_M = GUICtrlCreateLabel("Minute", 108, 178, 74, 14)
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)
Global $Combo_Hora = GUICtrlCreateCombo("", 24, 194, 74, 24, BitOR($CBS_DROPDOWN, $CBS_AUTOHSCROLL))
GUICtrlCreateLabel(":", 100, 196, 8, 18)
GUICtrlSetFont(-1, 11, 700, 0, "Segoe UI")
Global $Combo_Minuto = GUICtrlCreateCombo("", 108, 194, 74, 24, $CBS_DROPDOWNLIST)

GUICtrlCreateLabel("Quick presets", 196, 178, 100, 14)
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)
Global $Btn_P15 = GUICtrlCreateButton("15 min", 196, 193, 46, 26)
Global $Btn_P30 = GUICtrlCreateButton("30 min", 245, 193, 46, 26)
Global $Btn_P60 = GUICtrlCreateButton("1 h", 294, 193, 46, 26)
Global $Btn_P120 = GUICtrlCreateButton("2 h", 343, 193, 46, 26)

Global $Lbl_Preview = GUICtrlCreateLabel("", 24, 226, 376, 18)
GUICtrlSetFont(-1, 9, 600, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_BLUE)

Global $Label_Countdown = GUICtrlCreateLabel("00:00:00", 24, 250, 376, 56, BitOR($SS_CENTER, $SS_CENTERIMAGE, $SS_SUNKEN))
GUICtrlSetFont(-1, 30, 700, 0, "Consolas")
GUICtrlSetColor(-1, $C_ACCENT)
GUICtrlSetBkColor(-1, $C_PANEL)

Global $ProgressBar = GUICtrlCreateProgress(24, 312, 376, 10, $PBS_SMOOTH)

Global $Button_Start = GUICtrlCreateButton("START", 24, 332, 178, 38)
GUICtrlSetFont(-1, 11, 700, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_WHITE)
GUICtrlSetBkColor(-1, $C_GREEN)
Global $Button_Snooze5 = GUICtrlCreateButton("+5 min", 210, 332, 92, 38)
GUICtrlSetState(-1, $GUI_DISABLE)
Global $Button_Snooze15 = GUICtrlCreateButton("+15 min", 308, 332, 92, 38)
GUICtrlSetState(-1, $GUI_DISABLE)

GUICtrlCreateLabel("Recent:", 24, 382, 48, 18)
Global $Combo_Recent = GUICtrlCreateCombo("", 76, 378, 232, 24, $CBS_DROPDOWNLIST)
Global $Button_ClearRecent = GUICtrlCreateButton("Clear", 316, 377, 84, 24)

; ========================= TAB 2: KEEP AWAKE =================================
Global $Tab_Awake = GUICtrlCreateTabItem("Keep awake")

GUICtrlCreateLabel("Method:", 24, 104, 60, 18)
Global $Combo_Awake = GUICtrlCreateCombo("", 90, 100, 310, 24, $CBS_DROPDOWNLIST)
Global $Lbl_AwakeDesc = GUICtrlCreateLabel("", 24, 130, 376, 44)
GUICtrlSetFont(-1, 8, 400, 2, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)

GUICtrlCreateLabel("Act after", 24, 186, 62, 18)
Global $Combo_Idle = GUICtrlCreateCombo("", 90, 182, 64, 24, $CBS_DROPDOWNLIST)
GUICtrlCreateLabel("seconds without mouse or keyboard input", 160, 186, 240, 18)

GUICtrlCreateLabel("Nudge size", 24, 216, 66, 18)
Global $Combo_Nudge = GUICtrlCreateCombo("", 90, 212, 64, 24, $CBS_DROPDOWNLIST)
GUICtrlCreateLabel("px", 158, 216, 20, 18)
GUICtrlCreateLabel("Glide speed", 200, 216, 76, 18)
Global $Combo_Speed = GUICtrlCreateCombo("", 280, 212, 64, 24, $CBS_DROPDOWNLIST)

Global $Check_Always = GUICtrlCreateCheckbox("Keep active even when no timer is running", 24, 244, 376, 18)

GUICtrlCreateGroup("Live activity", 18, 270, 384, 146)
GUICtrlCreateLabel("Idle for", 30, 296, 54, 18)
Global $Lbl_IdleVal = GUICtrlCreateLabel("0 s", 88, 290, 120, 26)
GUICtrlSetFont(-1, 14, 700, 0, "Segoe UI")
Global $Button_TestNudge = GUICtrlCreateButton("Test nudge", 292, 290, 98, 24)
Global $Progress_Idle = GUICtrlCreateProgress(30, 322, 360, 10, $PBS_SMOOTH)
Global $Lbl_LastInput = GUICtrlCreateLabel("", 30, 342, 360, 16)
Global $Lbl_Nudges = GUICtrlCreateLabel("", 30, 362, 360, 16)
Global $Lbl_AwakeState = GUICtrlCreateLabel("", 30, 382, 360, 16)
GUICtrlSetFont(-1, 9, 600, 0, "Segoe UI")
GUICtrlCreateGroup("", -99, -99, 1, 1)

; =========================== TAB 3: OPTIONS ==================================
Global $Tab_Options = GUICtrlCreateTabItem("Options")

Global $Check_Sound = GUICtrlCreateCheckbox("Play warning beeps", 24, 102, 170, 18)
GUICtrlCreateLabel("Volume", 206, 104, 46, 18)
Global $Combo_Volume = GUICtrlCreateCombo("", 254, 100, 56, 24, $CBS_DROPDOWNLIST)
Global $Button_TestSound = GUICtrlCreateButton("Test", 318, 99, 76, 24)

GUICtrlCreateLabel("Warn me", 24, 134, 56, 18)
Global $Combo_Warn = GUICtrlCreateCombo("", 84, 130, 60, 24, $CBS_DROPDOWNLIST)
GUICtrlCreateLabel("seconds before the end", 150, 134, 200, 18)

Global $Check_Toast = GUICtrlCreateCheckbox("Show floating warning with Snooze / Cancel buttons", 24, 164, 376, 18)
Global $Check_Tray = GUICtrlCreateCheckbox("Minimize to the system tray", 24, 190, 376, 18)
Global $Check_Force = GUICtrlCreateCheckbox("Force-close open programs on Shut down, Restart and Log off", 24, 216, 376, 18)
Global $Check_OnTop = GUICtrlCreateCheckbox("Keep this window on top", 24, 242, 376, 18)

Global $Button_CheckUpdate = GUICtrlCreateButton("Check for updates", 24, 278, 126, 28)
Global $Button_Logs = GUICtrlCreateButton("Open log folder", 158, 278, 110, 28)
Global $Button_Help = GUICtrlCreateButton("Shortcuts", 276, 278, 124, 28)

Global $Lbl_Info = GUICtrlCreateLabel("Settings are saved automatically for your Windows user. Shut down and Restart are never restored at startup; the app always opens on a safe action." & @CRLF & @CRLF & "Save your work before starting a timer. Hibernate needs hibernation enabled in Windows.", 24, 322, 376, 84)
GUICtrlSetFont(-1, 8, 400, 0, "Segoe UI")
GUICtrlSetColor(-1, $C_MUTED)

GUICtrlCreateTabItem("")

; --- Update banner (visible only when a staged update is waiting) ---
Global $Button_Update = GUICtrlCreateButton("UPDATE READY - click to install", 10, 428, 400, 26)
GUICtrlSetColor(-1, $C_RED)
GUICtrlSetFont(-1, 9, 700, 0, "Segoe UI")
If FileExists(@ScriptDir & "\shutdown.tmp") Then
	GUICtrlSetState($Button_Update, $GUI_SHOW)
Else
	GUICtrlSetState($Button_Update, $GUI_HIDE)
EndIf

; --- Status bar ---
Global $StatusBar = _GUICtrlStatusBar_Create($Form_Main)
Global $g_aBarParts[3] = [82, 262, -1]
_GUICtrlStatusBar_SetParts($StatusBar, $g_aBarParts)
_GUICtrlStatusBar_SetText($StatusBar, "v" & FileGetVersion(@ScriptFullPath), 0)
_GUICtrlStatusBar_SetText($StatusBar, "Keep awake: off", 1)
_GUICtrlStatusBar_SetText($StatusBar, "Dev. By Fabricio Zambroni", 2)

; --- Keyboard shortcuts ---
Global $Dummy_Toggle = GUICtrlCreateDummy()
Global $Dummy_Tab1 = GUICtrlCreateDummy()
Global $Dummy_Tab2 = GUICtrlCreateDummy()
Global $Dummy_Tab3 = GUICtrlCreateDummy()
Global $g_aAccel[4][2] = [["^{ENTER}", $Dummy_Toggle], ["^1", $Dummy_Tab1], ["^2", $Dummy_Tab2], ["^3", $Dummy_Tab3]]
GUISetAccelerators($g_aAccel, $Form_Main)

; --- Tray menu ---
Global $iTray_Restore = TrayCreateItem("Restore")
TrayCreateItem("")
Global $iTray_Snooze = TrayCreateItem("Snooze +5 min")
Global $iTray_Stop = TrayCreateItem("STOP")
TrayItemSetState($iTray_Snooze, $GUI_DISABLE)
TrayItemSetState($iTray_Stop, $GUI_DISABLE)
TrayCreateItem("")
Global $iTray_Exit = TrayCreateItem("Exit")
; Show the tray menu only on right-click so a left-click can restore the window.
TraySetClick($TRAY_CLICK_SECONDARYUP)

; --- Load saved settings into the controls ---
_LoadSettings()
_SyncSettings()
_UpdateActionDesc()
_UpdateAwakeControls()
_UpdateModeUI()
_RefreshRecent()
_ApplyChip()
_ResetInputTracking()
If GUICtrlRead($Check_OnTop) = $GUI_CHECKED Then WinSetOnTop($Form_Main, "", 1)

OnAutoItExitRegister("_Cleanup")

; =============================================================================
; SHOW MAIN WINDOW
; =============================================================================
GUISetState(@SW_SHOW, $Form_Main)
GUISetState(@SW_RESTORE, $Form_Main)
$g_hTick = TimerInit()

; =============================================================================
; MAIN LOOP
; =============================================================================
While 1
	; A second launch only signals this event; the original instance owns its UI.
	_CheckRestoreRequest()

	$g_aMsg = GUIGetMsg(1)
	$g_nMsg = $g_aMsg[0]
	If $g_nMsg <> 0 Then
		; Control IDs are unique across both windows, so route by ID rather than by window handle.
		_HandleToastEvent($g_nMsg)
		_HandleMainEvent($g_nMsg)
	EndIf

	$g_iTrayMsg = TrayGetMsg()
	If $g_iTrayMsg <> 0 Then _HandleTray($g_iTrayMsg)

	; Everything time-based runs on a 500 ms tick.
	If TimerDiff($g_hTick) >= 500 Then
		$g_hTick = TimerInit()
		_OnTick()
	EndIf
	Sleep(10)
WEnd

; =============================================================================
;  EVENT HANDLERS
; =============================================================================

Func _HandleMainEvent($nMsg)
	Switch $nMsg
		Case $GUI_EVENT_CLOSE
			_RequestExit()
		Case $GUI_EVENT_MINIMIZE
			If $g_bTray Then _HideToTray()

			; -- Timer controls --
		Case $Button_Start, $Dummy_Toggle
			If $g_iStart = 1 Then
				_Stop()
			Else
				_StartTimer()
			EndIf
		Case $Button_Snooze5
			_Snooze(5)
		Case $Button_Snooze15
			_Snooze(15)
		Case $Btn_P15
			_ApplyPreset(0, 15)
		Case $Btn_P30
			_ApplyPreset(0, 30)
		Case $Btn_P60
			_ApplyPreset(1, 0)
		Case $Btn_P120
			_ApplyPreset(2, 0)
		Case $Combo_Action
			_SaveSettings()
			_UpdateActionDesc()
			_ApplyChip()
		Case $Radio_FixedTime, $Radio_Duration
			_SaveSettings()
			_UpdateModeUI()
		Case $Combo_Hora, $Combo_Minuto
			$g_sPreviewLast = ""
			_UpdatePreview()
		Case $Combo_Recent
			_PickRecent()
		Case $Button_ClearRecent
			_ClearHistory()

			; -- Keep-awake controls --
		Case $Combo_Awake
			_SaveSettings()
			_SyncSettings()
			_UpdateAwakeControls()
		Case $Combo_Idle, $Combo_Nudge, $Combo_Speed, $Check_Always
			_SaveSettings()
			_SyncSettings()
		Case $Button_TestNudge
			_TestNudge()

			; -- Options --
		Case $Check_Sound, $Combo_Volume, $Combo_Warn, $Check_Toast, $Check_Tray
			_SaveSettings()
			_SyncSettings()
		Case $Check_Force
			_SaveSettings()
			_SyncSettings()
			_UpdateActionDesc()
		Case $Check_OnTop
			_SaveSettings()
			If GUICtrlRead($Check_OnTop) = $GUI_CHECKED Then
				WinSetOnTop($Form_Main, "", 1)
			Else
				WinSetOnTop($Form_Main, "", 0)
			EndIf
		Case $Button_TestSound
			SoundSetWaveVolume(Number(GUICtrlRead($Combo_Volume)))
			SoundPlay($g_sWav07, 1)
			Sleep(150)
			SoundPlay($g_sWav01a, 0)
		Case $Button_Update, $Button_CheckUpdate
			_LogInfo("Manual update requested from UI.")
			_CheckGitHubUpdate(True)
		Case $Button_Logs
			DirCreate($g_sLogDir)
			ShellExecute($g_sLogDir)
		Case $Button_Help
			MsgBox(BitOR($MB_ICONINFORMATION, $MB_TOPMOST), "Shutdown - shortcuts", _
					"Ctrl+Enter" & @TAB & "Start / stop the timer" & @CRLF & _
					"Ctrl+1 / 2 / 3" & @TAB & "Timer / Keep awake / Options tab" & @CRLF & @CRLF & _
					"Tray menu: right-click the tray icon to snooze, stop or exit." & @CRLF & _
					"While a timer runs you can change the action, snooze with +5 / +15 min, or cancel from the warning popup.")

			; -- Tabs --
		Case $Tab_Ctl
			_UpdateActivityUI(True)
		Case $Dummy_Tab1
			GUICtrlSetState($Tab_Timer, $GUI_SHOW)
		Case $Dummy_Tab2
			GUICtrlSetState($Tab_Awake, $GUI_SHOW)
			_UpdateActivityUI(True)
		Case $Dummy_Tab3
			GUICtrlSetState($Tab_Options, $GUI_SHOW)
	EndSwitch
EndFunc   ;==>_HandleMainEvent

Func _HandleToastEvent($nMsg)
	Switch $nMsg
		Case $g_idToastClose
			$g_bToastDismissed = True
			_HideToast()
		Case $g_idToastSnooze
			_Snooze(5)
		Case $g_idToastCancel
			_Stop()
	EndSwitch
EndFunc   ;==>_HandleToastEvent

Func _HandleTray($iMsg)
	Switch $iMsg
		Case $TRAY_EVENT_PRIMARYUP, $TRAY_EVENT_PRIMARYDOUBLE, $iTray_Restore
			_ShowMainWindow()
		Case $iTray_Snooze
			_Snooze(5)
		Case $iTray_Stop
			_Stop()
		Case $iTray_Exit
			_RequestExit()
	EndSwitch
EndFunc   ;==>_HandleTray

; Runs every 500 ms.
Func _OnTick()
	_SyncSettings()
	_TrackActivity()
	If $g_iStart = 1 Then
		_CountDown()
	Else
		If GUICtrlRead($Tab_Ctl) = 0 Then _UpdatePreview()
	EndIf
	_KeepAwakeTick()
	_UpdateActivityUI(False)
EndFunc   ;==>_OnTick

; =============================================================================
;  SETTINGS
; =============================================================================

Func _RegGet($sName, $sDef = "")
	Local $s = RegRead($REG, $sName)
	If @error Or $s = "" Then Return $sDef
	Return $s
EndFunc   ;==>_RegGet

Func _RegSet($sName, $sValue)
	RegWrite($REG, $sName, "REG_SZ", $sValue)
EndFunc   ;==>_RegSet

Func _ListIndex($sText, ByRef $aList)
	For $i = 0 To UBound($aList) - 1
		If $aList[$i] = $sText Then Return $i
	Next
	Return -1
EndFunc   ;==>_ListIndex

; Returns $sVal if it is one of the pipe-separated items of $sItems, otherwise $sDef.
Func _PickInList($sItems, $sVal, $sDef)
	If StringInStr("|" & $sItems & "|", "|" & $sVal & "|") Then Return $sVal
	Return $sDef
EndFunc   ;==>_PickInList

Func _LoadSettings()
	; --- Action: destructive actions are never restored at startup ---
	Local $iAct = 7
	Local $iSaved = _ListIndex(_RegGet("Action", ""), $g_aActionName)
	If $iSaved >= 5 Then $iAct = $iSaved
	GUICtrlSetData($Combo_Action, "|" & _ArrayToString($g_aActionName, "|"), $g_aActionName[$iAct])

	; --- Time ---
	If _RegGet("TimeMode", "1") = "1" Then
		GUICtrlSetState($Radio_Duration, $GUI_CHECKED)
	Else
		GUICtrlSetState($Radio_FixedTime, $GUI_CHECKED)
	EndIf
	_SetHM(Int(_RegGet("Hour", "01")), Int(_RegGet("Minute", "00")))

	; --- Keep awake (migrates the old jiggler checkboxes on first run) ---
	Local $sMode = _RegGet("AwakeMode", "")
	If $sMode = "" Then
		$sMode = "0"
		If _RegGet("MouseMove", "0") = "1" Then
			$sMode = "4"
			If _RegGet("Whisper", "0") = "1" Then $sMode = "2"
		EndIf
	EndIf
	Local $iMode = Int($sMode)
	If $iMode < 0 Or $iMode > 4 Then $iMode = 0
	GUICtrlSetData($Combo_Awake, "|" & _ArrayToString($g_aAwakeName, "|"), $g_aAwakeName[$iMode])

	Local $sIdleItems = "5|10|15|20|30|45|60|90|120|180|300"
	GUICtrlSetData($Combo_Idle, "|" & $sIdleItems, _PickInList($sIdleItems, _RegGet("IdleSec", "30"), "30"))
	Local $sNudgeItems = "1|2|3|4|5|8|10|15|20|30|50"
	GUICtrlSetData($Combo_Nudge, "|" & $sNudgeItems, _PickInList($sNudgeItems, _RegGet("NudgePx", _RegGet("MouseWhisper", "5")), "5"))
	Local $sSpeedItems = "0|5|10|20|30|40|50|60|80|100"
	GUICtrlSetData($Combo_Speed, "|" & $sSpeedItems, _PickInList($sSpeedItems, _RegGet("MoveSpeed", _RegGet("MouseSpeed", "20")), "20"))
	_SetCheck($Check_Always, _RegGet("AlwaysAwake", "0"))

	; --- Options ---
	_SetCheck($Check_Sound, _RegGet("Sound", "1"))
	Local $sVolItems = "5|10|20|30|40|50|60|70|80|90|100"
	GUICtrlSetData($Combo_Volume, "|" & $sVolItems, _PickInList($sVolItems, _RegGet("Volume_Set", "30"), "30"))
	Local $sWarnItems = "30|60|120|300"
	GUICtrlSetData($Combo_Warn, "|" & $sWarnItems, _PickInList($sWarnItems, _RegGet("WarnSec", "60"), "60"))
	_SetCheck($Check_Toast, _RegGet("Toast", "1"))
	_SetCheck($Check_Tray, _RegGet("TrayCheck", "0"))
	_SetCheck($Check_Force, _RegGet("ForceClose", "1"))
	_SetCheck($Check_OnTop, _RegGet("OnTop", "0"))
EndFunc   ;==>_LoadSettings

Func _SetCheck($idCtrl, $sValue)
	If $sValue = "1" Then
		GUICtrlSetState($idCtrl, $GUI_CHECKED)
	Else
		GUICtrlSetState($idCtrl, $GUI_UNCHECKED)
	EndIf
EndFunc   ;==>_SetCheck

Func _CheckVal($idCtrl)
	If GUICtrlRead($idCtrl) = $GUI_CHECKED Then Return "1"
	Return "0"
EndFunc   ;==>_CheckVal

Func _SaveSettings()
	_RegSet("Action", GUICtrlRead($Combo_Action))
	If GUICtrlRead($Radio_Duration) = $GUI_CHECKED Then
		_RegSet("TimeMode", "1")
	Else
		_RegSet("TimeMode", "0")
	EndIf
	_RegSet("AwakeMode", String(_ListIndex(GUICtrlRead($Combo_Awake), $g_aAwakeName)))
	_RegSet("IdleSec", GUICtrlRead($Combo_Idle))
	_RegSet("NudgePx", GUICtrlRead($Combo_Nudge))
	_RegSet("MoveSpeed", GUICtrlRead($Combo_Speed))
	_RegSet("AlwaysAwake", _CheckVal($Check_Always))
	_RegSet("Sound", _CheckVal($Check_Sound))
	_RegSet("Volume_Set", GUICtrlRead($Combo_Volume))
	_RegSet("WarnSec", GUICtrlRead($Combo_Warn))
	_RegSet("Toast", _CheckVal($Check_Toast))
	_RegSet("TrayCheck", _CheckVal($Check_Tray))
	_RegSet("ForceClose", _CheckVal($Check_Force))
	_RegSet("OnTop", _CheckVal($Check_OnTop))
EndFunc   ;==>_SaveSettings

; Copies the control values into the cached globals used by the timer logic.
Func _SyncSettings()
	Local $iMode = _ListIndex(GUICtrlRead($Combo_Awake), $g_aAwakeName)
	If $iMode < 0 Then $iMode = 0
	$g_iAwakeMode = $iMode
	$g_iIdleSec = Number(GUICtrlRead($Combo_Idle))
	If $g_iIdleSec < 3 Then $g_iIdleSec = 3
	$g_iNudgePx = Number(GUICtrlRead($Combo_Nudge))
	If $g_iNudgePx < 1 Then $g_iNudgePx = 1
	$g_iMoveSpeed = Number(GUICtrlRead($Combo_Speed))
	$g_iWarnSec = Number(GUICtrlRead($Combo_Warn))
	If $g_iWarnSec < 15 Then $g_iWarnSec = 60
	$g_bAlways = (GUICtrlRead($Check_Always) = $GUI_CHECKED)
	$g_bForce = (GUICtrlRead($Check_Force) = $GUI_CHECKED)
	$g_bTray = (GUICtrlRead($Check_Tray) = $GUI_CHECKED)
	$g_bToastOn = (GUICtrlRead($Check_Toast) = $GUI_CHECKED)
	$g_bSound = (GUICtrlRead($Check_Sound) = $GUI_CHECKED)
EndFunc   ;==>_SyncSettings

; =============================================================================
;  SMALL HELPERS
; =============================================================================

Func _BuildNumList($iFrom, $iTo, $sFmt)
	Local $s = ""
	For $i = $iFrom To $iTo
		$s &= "|" & StringFormat($sFmt, $i)
	Next
	Return $s
EndFunc   ;==>_BuildNumList

Func _FormatHMS($iSeconds)
	If $iSeconds < 0 Then $iSeconds = 0
	Local $h = Int($iSeconds / 3600)
	Local $m = Int(($iSeconds - $h * 3600) / 60)
	Local $s = $iSeconds - $h * 3600 - $m * 60
	Return StringFormat("%02d:%02d:%02d", $h, $m, $s)
EndFunc   ;==>_FormatHMS

Func _FriendlyDur($iSec)
	Local $iH = Int($iSec / 3600)
	Local $iM = Int(Mod($iSec, 3600) / 60)
	If $iH > 0 Then Return $iH & " h " & $iM & " min"
	If $iM > 0 Then Return $iM & " min"
	Return $iSec & " s"
EndFunc   ;==>_FriendlyDur

Func _FriendlyEnd($sEnd)
	Local $aMon[12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	Local $sDate = StringLeft($sEnd, 10)
	Local $sTime = StringMid($sEnd, 12, 5)
	Local $iDays = _DateDiff('D', @YEAR & "/" & @MON & "/" & @MDAY, $sDate)
	If $iDays = 0 Then Return "today at " & $sTime
	If $iDays = 1 Then Return "tomorrow at " & $sTime
	Local $iMon = Int(StringMid($sDate, 6, 2))
	Return $aMon[$iMon - 1] & " " & Int(StringRight($sDate, 2)) & " at " & $sTime
EndFunc   ;==>_FriendlyEnd

Func _SysMetric($iIndex)
	Return DllCall("user32.dll", "int", "GetSystemMetrics", "int", $iIndex)[0]
EndFunc   ;==>_SysMetric

; Accurate cursor position via WinAPI (MouseGetPos can mis-report on mixed-DPI setups).
Func _CursorPos()
	Local $tPT = DllStructCreate("int X; int Y")
	DllCall("user32.dll", "bool", "GetCursorPos", "struct*", $tPT)
	Local $a[2] = [DllStructGetData($tPT, "X"), DllStructGetData($tPT, "Y")]
	Return $a
EndFunc   ;==>_CursorPos

; Work area [left, top, right, bottom] of the monitor under the cursor.
Func _ActiveMonitorWorkArea()
	Local $tPT = DllStructCreate("int X; int Y")
	DllCall("user32.dll", "bool", "GetCursorPos", "struct*", $tPT)
	; Pass the POINT by value as one 64-bit integer (X in the low half, Y in the high half).
	Local $tPack = DllStructCreate("int64", DllStructGetPtr($tPT))
	; MONITOR_DEFAULTTONEAREST = 2
	Local $aMon = DllCall("user32.dll", "handle", "MonitorFromPoint", "int64", DllStructGetData($tPack, 1), "dword", 2)
	Local $a[4] = [0, 0, @DesktopWidth, @DesktopHeight]
	If @error Then Return $a
	Local $tMI = DllStructCreate("dword cbSize;int rcL;int rcT;int rcR;int rcB;int wkL;int wkT;int wkR;int wkB;dword flags")
	DllStructSetData($tMI, "cbSize", DllStructGetSize($tMI))
	Local $aInfo = DllCall("user32.dll", "bool", "GetMonitorInfoW", "handle", $aMon[0], "struct*", $tMI)
	If @error Then Return $a
	If Not $aInfo[0] Then Return $a
	$a[0] = DllStructGetData($tMI, "wkL")
	$a[1] = DllStructGetData($tMI, "wkT")
	$a[2] = DllStructGetData($tMI, "wkR")
	$a[3] = DllStructGetData($tMI, "wkB")
	If $a[2] = 0 And $a[3] = 0 Then
		$a[0] = 0
		$a[1] = 0
		$a[2] = @DesktopWidth
		$a[3] = @DesktopHeight
	EndIf
	Return $a
EndFunc   ;==>_ActiveMonitorWorkArea

Func _GdiDelete($hObj)
	If $hObj Then DllCall("gdi32.dll", "bool", "DeleteObject", "handle", $hObj)
EndFunc   ;==>_GdiDelete

Func _SetWinTitle($sTitle)
	If $sTitle = $g_sTitleLast Then Return
	$g_sTitleLast = $sTitle
	WinSetTitle($Form_Main, "", $sTitle)
EndFunc   ;==>_SetWinTitle

; =============================================================================
;  UI STATE HELPERS
; =============================================================================

Func _ActionIndex()
	Local $i = _ListIndex(GUICtrlRead($Combo_Action), $g_aActionName)
	If $i < 0 Then $i = 7
	Return $i
EndFunc   ;==>_ActionIndex

Func _UpdateActionDesc()
	Local $iA = _ActionIndex()
	Local $sDesc = $g_aActionDesc[$iA]
	If $iA = 0 Or $iA = 1 Or $iA = 4 Then
		If $g_bForce Then
			$sDesc &= " Open programs are closed without asking."
		Else
			$sDesc &= " Programs may ask to save first."
		EndIf
	EndIf
	GUICtrlSetData($Lbl_ActionDesc, $sDesc)
EndFunc   ;==>_UpdateActionDesc

Func _SetChip($sState, $iBk, $sInfo)
	GUICtrlSetData($Lbl_ChipState, $sState)
	GUICtrlSetBkColor($Lbl_ChipState, $iBk)
	GUICtrlSetBkColor($Lbl_ChipInfo, $iBk)
	GUICtrlSetData($Lbl_ChipInfo, $sInfo)
EndFunc   ;==>_SetChip

Func _ApplyChip()
	Local $iA = _ActionIndex()
	If $g_iStart <> 1 Then
		_SetChip("READY", $C_BLUE, "Action: " & $g_aActionShort[$iA])
		Return
	EndIf
	Local $sInfo = $g_aActionShort[$iA] & " at " & StringMid($g_sEndDate, 12, 5)
	Switch $g_iVisual
		Case 1
			_SetChip("ENDING SOON", $C_ORANGE, $sInfo)
		Case 2
			_SetChip("ENDING NOW", $C_RED, $sInfo)
		Case Else
			_SetChip("RUNNING", $C_GREEN, $sInfo)
	EndSwitch
EndFunc   ;==>_ApplyChip

Func _SetVisual($iNew)
	If $iNew = $g_iVisual Then Return
	$g_iVisual = $iNew
	Switch $iNew
		Case 0
			GUICtrlSetBkColor($Label_Countdown, $C_PANEL)
			GUICtrlSetColor($Label_Countdown, $C_ACCENT)
			TraySetState(8)
		Case 1
			GUICtrlSetBkColor($Label_Countdown, $C_PANEL)
			GUICtrlSetColor($Label_Countdown, $C_AMBER)
			TraySetState(4)
		Case 2
			TraySetState(4)
	EndSwitch
	_ApplyChip()
EndFunc   ;==>_SetVisual

Func _UpdateModeUI()
	If GUICtrlRead($Radio_Duration) = $GUI_CHECKED Then
		GUICtrlSetData($Lbl_H, "Hours")
		GUICtrlSetData($Lbl_M, "Minutes")
	Else
		GUICtrlSetData($Lbl_H, "Hour (0-23)")
		GUICtrlSetData($Lbl_M, "Minute")
	EndIf
	$g_sPreviewLast = ""
	If $g_iStart <> 1 Then _UpdatePreview()
EndFunc   ;==>_UpdateModeUI

Func _UpdateAwakeControls()
	GUICtrlSetData($Lbl_AwakeDesc, $g_aAwakeDesc[$g_iAwakeMode])
	Local $iIdle = $GUI_DISABLE
	Local $iNudge = $GUI_DISABLE
	Local $iSpeed = $GUI_DISABLE
	Local $iAlways = $GUI_DISABLE
	Local $iTest = $GUI_DISABLE
	If $g_iAwakeMode >= 1 Then $iAlways = $GUI_ENABLE
	If $g_iAwakeMode >= 2 Then
		$iIdle = $GUI_ENABLE
		$iTest = $GUI_ENABLE
	EndIf
	If $g_iAwakeMode = 2 Then $iNudge = $GUI_ENABLE
	If $g_iAwakeMode = 4 Then $iSpeed = $GUI_ENABLE
	GUICtrlSetState($Combo_Idle, $iIdle)
	GUICtrlSetState($Combo_Nudge, $iNudge)
	GUICtrlSetState($Combo_Speed, $iSpeed)
	GUICtrlSetState($Check_Always, $iAlways)
	GUICtrlSetState($Button_TestNudge, $iTest)
EndFunc   ;==>_UpdateAwakeControls

Func _SetRunningUI($bRun)
	Local $iLock = $GUI_ENABLE
	Local $iSnz = $GUI_DISABLE
	If $bRun Then
		$iLock = $GUI_DISABLE
		$iSnz = $GUI_ENABLE
	EndIf
	GUICtrlSetState($Combo_Hora, $iLock)
	GUICtrlSetState($Combo_Minuto, $iLock)
	GUICtrlSetState($Radio_FixedTime, $iLock)
	GUICtrlSetState($Radio_Duration, $iLock)
	GUICtrlSetState($Btn_P15, $iLock)
	GUICtrlSetState($Btn_P30, $iLock)
	GUICtrlSetState($Btn_P60, $iLock)
	GUICtrlSetState($Btn_P120, $iLock)
	GUICtrlSetState($Combo_Recent, $iLock)
	GUICtrlSetState($Button_ClearRecent, $iLock)
	GUICtrlSetState($Button_Snooze5, $iSnz)
	GUICtrlSetState($Button_Snooze15, $iSnz)
	TrayItemSetState($iTray_Snooze, $iSnz)
	TrayItemSetState($iTray_Stop, $iSnz)
	; One button toggles between START and STOP (show/hide on tab controls is unreliable).
	If $bRun Then
		GUICtrlSetData($Button_Start, "STOP")
		GUICtrlSetBkColor($Button_Start, $C_RED)
	Else
		GUICtrlSetData($Button_Start, "START")
		GUICtrlSetBkColor($Button_Start, $C_GREEN)
	EndIf
EndFunc   ;==>_SetRunningUI

Func _ShowMainWindow()
	GUISetState(@SW_SHOW, $Form_Main)
	GUISetState(@SW_RESTORE, $Form_Main)
	Opt("TrayIconHide", 1)
	WinActivate($Form_Main)
EndFunc   ;==>_ShowMainWindow

Func _HideToTray()
	GUISetState(@SW_HIDE, $Form_Main)
	Opt("TrayIconHide", 0)
EndFunc   ;==>_HideToTray

Func _RequestExit()
	If $g_iStart = 1 Then
		If MsgBox(BitOR($MB_YESNO, $MB_ICONQUESTION, $MB_DEFBUTTON2, $MB_TOPMOST), "Shutdown", "A timer is running. Exit and cancel it?") <> $IDYES Then Return
	EndIf
	_AppExit()
EndFunc   ;==>_RequestExit

Func _AppExit()
	Exit
EndFunc   ;==>_AppExit

Func _Cleanup()
	; Always hand sleep control back to Windows.
	DllCall("kernel32.dll", "dword", "SetThreadExecutionState", "dword", 0x80000000)
	_LogInfo("App closed.")
	If $g_hImageIcon Then _GDIPlus_ImageDispose($g_hImageIcon)
	_GDIPlus_Shutdown()
EndFunc   ;==>_Cleanup

; =============================================================================
;  TIME INPUT, PREVIEW AND HISTORY
; =============================================================================

Func _SetHM($iH, $iM)
	Local $sH = StringFormat("%02d", $iH)
	Local $sList = $g_sHourList
	If $iH > 23 Then $sList &= "|" & $sH
	GUICtrlSetData($Combo_Hora, $sList, $sH)
	GUICtrlSetData($Combo_Minuto, $g_sMinList, StringFormat("%02d", $iM))
EndFunc   ;==>_SetHM

Func _ApplyPreset($iH, $iM)
	If $g_iStart = 1 Then Return
	GUICtrlSetState($Radio_Duration, $GUI_CHECKED)
	_SetHM($iH, $iM)
	_SaveSettings()
	_UpdateModeUI()
EndFunc   ;==>_ApplyPreset

; Works out the end date from the selected time. Returns False and fills $sErr when invalid.
Func _ResolveTarget(ByRef $sEnd, ByRef $iSec, ByRef $sErr)
	Local $sH = StringStripWS(GUICtrlRead($Combo_Hora), 8)
	Local $sM = StringStripWS(GUICtrlRead($Combo_Minuto), 8)
	If Not StringIsDigit($sH) Or Not StringIsDigit($sM) Then
		$sErr = "Enter the hour and minute as numbers."
		Return False
	EndIf
	Local $iH = Int($sH)
	Local $iM = Int($sM)
	If $iM > 59 Then
		$sErr = "Minutes must be between 0 and 59."
		Return False
	EndIf

	If GUICtrlRead($Radio_Duration) = $GUI_CHECKED Then
		If $iH > 99 Then
			$sErr = "Hours must be 99 or less."
			Return False
		EndIf
		If $iH * 60 + $iM = 0 Then
			$sErr = "The duration must be longer than zero."
			Return False
		EndIf
		$sEnd = _DateAdd('n', $iH * 60 + $iM, _NowCalc())
	Else
		If $iH > 23 Then
			$sErr = "Hour must be between 0 and 23."
			Return False
		EndIf
		$sEnd = @YEAR & "/" & @MON & "/" & @MDAY & " " & StringFormat("%02d:%02d:00", $iH, $iM)
		; If that time has already passed today, schedule it for tomorrow.
		If _DateDiff('s', _NowCalc(), $sEnd) < 0 Then
			$sEnd = _DateAdd('D', 1, $sEnd)
		EndIf
	EndIf

	$iSec = _DateDiff('s', _NowCalc(), $sEnd)
	If $iSec < 16 Then
		$sErr = "Choose a time more than 15 seconds ahead."
		Return False
	EndIf
	Return True
EndFunc   ;==>_ResolveTarget

Func _UpdatePreview()
	Local $sEnd = ""
	Local $iSec = 0
	Local $sErr = ""
	Local $sText, $iColor
	If _ResolveTarget($sEnd, $iSec, $sErr) Then
		$sText = "Runs " & _FriendlyEnd($sEnd) & "  (in " & _FriendlyDur($iSec) & ")"
		$iColor = $C_BLUE
	Else
		$sText = $sErr
		$iColor = $C_RED
	EndIf
	If $sText = $g_sPreviewLast Then Return
	$g_sPreviewLast = $sText
	GUICtrlSetData($Lbl_Preview, $sText)
	GUICtrlSetColor($Lbl_Preview, $iColor)
EndFunc   ;==>_UpdatePreview

Func _RefreshRecent()
	Local $sList = _RegGet("History", "")
	Local $sItems = $RECENT_HINT
	If StringStripWS($sList, 3) <> "" Then $sItems &= "|" & $sList
	GUICtrlSetData($Combo_Recent, "|" & $sItems, $RECENT_HINT)
EndFunc   ;==>_RefreshRecent

Func _AddHistory($sEntry)
	Local $aOld = StringSplit(_RegGet("History", ""), "|", 2)
	Local $sNew = $sEntry
	Local $iCount = 1
	Local $sItem
	For $i = 0 To UBound($aOld) - 1
		$sItem = StringStripWS($aOld[$i], 3)
		If $sItem = "" Or $sItem = $sEntry Then ContinueLoop
		If $iCount >= 10 Then ExitLoop
		$sNew &= "|" & $sItem
		$iCount += 1
	Next
	_RegSet("History", $sNew)
	_RefreshRecent()
EndFunc   ;==>_AddHistory

Func _PickRecent()
	Local $sSel = GUICtrlRead($Combo_Recent)
	If $sSel = "" Or $sSel = $RECENT_HINT Then Return
	Local $aT = StringRegExp($sSel, "(\d+):(\d+)", 1)
	If @error Then
		_RefreshRecent()
		Return
	EndIf
	If StringLeft($sSel, 3) = "For" Then
		GUICtrlSetState($Radio_Duration, $GUI_CHECKED)
	Else
		GUICtrlSetState($Radio_FixedTime, $GUI_CHECKED)
	EndIf
	_SetHM(Int($aT[0]), Int($aT[1]))
	_SaveSettings()
	_UpdateModeUI()
	_RefreshRecent()
EndFunc   ;==>_PickRecent

Func _ClearHistory()
	_RegSet("History", "")
	_RefreshRecent()
EndFunc   ;==>_ClearHistory

; =============================================================================
;  TIMER START / STOP / SNOOZE
; =============================================================================

Func _StartTimer()
	Local $sEnd = ""
	Local $iSec = 0
	Local $sErr = ""
	If Not _ResolveTarget($sEnd, $iSec, $sErr) Then
		MsgBox(BitOR($MB_ICONWARNING, $MB_TOPMOST), "Shutdown", $sErr)
		Return
	EndIf

	; Persist the chosen time and add it to the recent list.
	Local $sHM = StringFormat("%02d:%02d", Int(GUICtrlRead($Combo_Hora)), Int(GUICtrlRead($Combo_Minuto)))
	_RegSet("Hour", StringLeft($sHM, 2))
	_RegSet("Minute", StringRight($sHM, 2))
	If GUICtrlRead($Radio_Duration) = $GUI_CHECKED Then
		_AddHistory("For " & $sHM)
	Else
		_AddHistory("At " & $sHM)
	EndIf
	_SaveSettings()

	$g_sEndDate = $sEnd
	$g_iTotalSeconds = $iSec
	$g_iStart = 1
	$g_iVisual = -1
	$g_bFlash = False
	$g_bToastDismissed = False
	$g_iSecBuff = -1
	$g_sHMSLast = ""

	_SetRunningUI(True)
	_SetVisual(0)
	GUICtrlSetData($Lbl_Preview, "Runs " & _FriendlyEnd($g_sEndDate))
	GUICtrlSetColor($Lbl_Preview, $C_GREEN)
	$g_sPreviewLast = ""
	_LogInfo("Timer started. End: " & $g_sEndDate & "  Action: " & $g_aActionName[_ActionIndex()])
	_CountDown()
EndFunc   ;==>_StartTimer

Func _Stop()
	If $g_iStart = 1 Then _LogInfo("Timer stopped.")
	$g_iStart = 0
	$g_bToastDismissed = False
	_HideToast()
	TraySetToolTip()
	GUICtrlSetData($Label_Countdown, "00:00:00")
	GUICtrlSetData($ProgressBar, 0)
	$g_sHMSLast = ""
	$g_iVisual = -1
	_SetVisual(0)
	_SetRunningUI(False)
	_SetWinTitle("Shutdown")
	_UpdateModeUI()
EndFunc   ;==>_Stop

Func _Snooze($iMin)
	If $g_iStart <> 1 Then Return
	$g_sEndDate = _DateAdd('n', $iMin, $g_sEndDate)
	$g_iTotalSeconds += $iMin * 60
	$g_bToastDismissed = False
	_HideToast()
	_LogInfo("Timer snoozed by " & $iMin & " min. New end: " & $g_sEndDate)
	GUICtrlSetData($Lbl_Preview, "Runs " & _FriendlyEnd($g_sEndDate))
	_CountDown()
EndFunc   ;==>_Snooze

; Called every 500 ms while a timer runs.
Func _CountDown()
	Local $iSec = _DateDiff('s', _NowCalc(), $g_sEndDate)

	If $iSec <= 0 Then
		GUICtrlSetData($Label_Countdown, "00:00:00")
		GUICtrlSetData($ProgressBar, 100)
		_ExecuteAction()
		Return
	EndIf

	Local $sHMS = _FormatHMS($iSec)
	If $sHMS <> $g_sHMSLast Then
		$g_sHMSLast = $sHMS
		GUICtrlSetData($Label_Countdown, $sHMS)
		TraySetToolTip($g_aActionTitle[_ActionIndex()] & "  in  " & $sHMS)
		_SetWinTitle("Shutdown - " & $sHMS)
		If $g_iTotalSeconds > 0 Then
			GUICtrlSetData($ProgressBar, Int((($g_iTotalSeconds - $iSec) / $g_iTotalSeconds) * 100))
		EndIf
	EndIf

	If $iSec <= $g_iWarnSec Then
		_PlayWarnSound($iSec)
		If $g_bToastOn And Not $g_bToastDismissed Then
			If Not $g_bToastVisible Then _ShowToast()
			_RenderToast($g_aActionTitle[_ActionIndex()], $sHMS, Int((($g_iWarnSec - $iSec) / $g_iWarnSec) * 100), $iSec)
		Else
			_HideToast()
		EndIf

		If $iSec <= 30 Then
			; Final phase: flash the countdown panel and the status chip.
			_SetVisual(2)
			$g_bFlash = Not $g_bFlash
			If $g_bFlash Then
				GUICtrlSetBkColor($Label_Countdown, $C_RED)
				GUICtrlSetColor($Label_Countdown, $C_WHITE)
				GUICtrlSetBkColor($Lbl_ChipState, $C_RED)
				GUICtrlSetBkColor($Lbl_ChipInfo, $C_RED)
			Else
				GUICtrlSetBkColor($Label_Countdown, $C_PANEL)
				GUICtrlSetColor($Label_Countdown, $C_AMBER)
				GUICtrlSetBkColor($Lbl_ChipState, $C_ORANGE)
				GUICtrlSetBkColor($Lbl_ChipInfo, $C_ORANGE)
			EndIf
			DllCall("user32.dll", "bool", "FlashWindow", "hwnd", $Form_Main, "bool", True)
		Else
			_SetVisual(1)
		EndIf
	Else
		_SetVisual(0)
		_HideToast()
	EndIf
EndFunc   ;==>_CountDown

Func _PlayWarnSound($iSec)
	If Not $g_bSound Then Return
	If @SEC = $g_iSecBuff Then Return
	$g_iSecBuff = @SEC
	; Outside the last minute, beep only every 30 seconds.
	If $iSec > 60 And Mod(Number(@SEC), 30) <> 0 Then Return
	SoundSetWaveVolume(Number(GUICtrlRead($Combo_Volume)))
	If $iSec <= 10 Then
		SoundPlay($g_sWav01a, 0)
	Else
		SoundPlay($g_sWav07, 0)
	EndIf
EndFunc   ;==>_PlayWarnSound

; =============================================================================
;  EXECUTE THE SCHEDULED ACTION
; =============================================================================

Func _ExecuteAction()
	_HideToast()
	Local $iA = _ActionIndex()
	_LogInfo("Action executing: " & $g_aActionName[$iA])

	Switch $iA
		Case 0
			If $g_bForce Then
				Shutdown(5)   ; Shutdown + force close apps
			Else
				Shutdown(1)
			EndIf
			Exit
		Case 1
			If $g_bForce Then
				Shutdown(6)   ; Restart + force close apps
			Else
				Shutdown(2)
			EndIf
			Exit
		Case 2
			Shutdown(64)      ; Hibernate
			_LogInfo("Hibernate command returned (resumed or not available).")
			_Stop()
		Case 3
			Shutdown(32)      ; Sleep (standby)
			_LogInfo("Sleep command returned (resumed or not available).")
			_Stop()
		Case 4
			If $g_bForce Then
				Shutdown(4)   ; Log off + force
			Else
				Shutdown(0)
			EndIf
			Exit
		Case 5
			DllCall("user32.dll", "bool", "LockWorkStation")
			_Stop()
		Case 6
			_AppExit()
		Case Else
			_Stop()
	EndSwitch
EndFunc   ;==>_ExecuteAction

; =============================================================================
;  KEEP AWAKE  -  watches keyboard AND mouse, nudges only when you are idle
; =============================================================================

Func _GetInputTick()
	Local $aR = DllCall("user32.dll", "bool", "GetLastInputInfo", "struct*", $g_tLII)
	If @error Then Return -1
	If Not $aR[0] Then Return -1
	Return DllStructGetData($g_tLII, "dwTime")
EndFunc   ;==>_GetInputTick

Func _GetTickCount()
	Local $aR = DllCall("kernel32.dll", "dword", "GetTickCount")
	If @error Then Return 0
	Return $aR[0]
EndFunc   ;==>_GetTickCount

; Starts the idle clock from Windows' own idea of how long the user has been away.
Func _ResetInputTracking()
	Local $iTick = _GetInputTick()
	$g_iKnownInputTick = $iTick
	$g_aLastPos = _CursorPos()
	$g_hIdle = TimerInit()
	If $iTick <> -1 Then
		Local $iIdleMs = BitAND(_GetTickCount() - $iTick, 0x7FFFFFFF)
		$g_hIdle = TimerInit() - $iIdleMs
	EndIf
EndFunc   ;==>_ResetInputTracking

; Detects real user input. Input produced by our own nudges is recognised and ignored,
; because _DoNudge records Windows' input tick right after it acts.
Func _TrackActivity()
	Local $iTick = _GetInputTick()
	If $iTick = -1 Then Return
	If $iTick = $g_iKnownInputTick Then Return
	$g_iKnownInputTick = $iTick
	If $g_hNudgeStamp <> 0 And TimerDiff($g_hNudgeStamp) < 300 Then Return

	; Genuine keyboard / mouse activity: restart the idle clock.
	$g_hIdle = TimerInit()
	Local $aPos = _CursorPos()
	If $aPos[0] <> $g_aLastPos[0] Or $aPos[1] <> $g_aLastPos[1] Then
		$g_sLastInputKind = "Mouse movement"
	Else
		$g_sLastInputKind = "Keyboard or mouse click"
	EndIf
	$g_aLastPos = $aPos
EndFunc   ;==>_TrackActivity

Func _KeepAwakeActive()
	If $g_iAwakeMode = 0 Then Return False
	If $g_iStart = 1 Then Return True
	Return $g_bAlways
EndFunc   ;==>_KeepAwakeActive

; ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED while keep-awake is active.
Func _ApplyExecState($bOn)
	If $bOn = $g_bExecApplied Then Return
	Local $iFlags = 0x80000000
	If $bOn Then $iFlags = BitOR($iFlags, 0x00000001, 0x00000002)
	DllCall("kernel32.dll", "dword", "SetThreadExecutionState", "dword", $iFlags)
	$g_bExecApplied = $bOn
	_LogVerbose("Execution state " & $bOn)
EndFunc   ;==>_ApplyExecState

Func _KeepAwakeTick()
	Local $bActive = _KeepAwakeActive()
	_ApplyExecState($bActive)

	If Not $bActive Then
		If $g_iAwakeMode = 0 Then
			$g_sAwakeState = "Off"
		Else
			$g_sAwakeState = "Standing by - starts with the timer"
		EndIf
		Return
	EndIf
	If $g_iAwakeMode = 1 Then
		$g_sAwakeState = "Active - sleep is blocked, no input sent"
		Return
	EndIf
	If $g_iStart = 1 And _DateDiff('s', _NowCalc(), $g_sEndDate) <= 30 Then
		$g_sAwakeState = "Paused - the timer ends in under 30 s"
		Return
	EndIf

	Local $iIdle = Int(TimerDiff($g_hIdle) / 1000)
	If $iIdle >= $g_iIdleSec Then
		_DoNudge()
		$g_sAwakeState = "Nudge sent"
	ElseIf $iIdle < 2 Then
		$g_sAwakeState = "You are active - nothing to do"
	Else
		$g_sAwakeState = "Idle - next nudge in " & ($g_iIdleSec - $iIdle) & " s"
	EndIf
EndFunc   ;==>_KeepAwakeTick

; Absolute mouse_event: generates a REAL input event (SetCursorPos does not),
; normalised across the whole virtual desktop so it is monitor and DPI independent.
Func _MouseAbsMove($iX, $iY)
	Local $iVX = _SysMetric(76)
	Local $iVY = _SysMetric(77)
	Local $iVW = _SysMetric(78)
	Local $iVH = _SysMetric(79)
	If $iX < $iVX Then $iX = $iVX
	If $iY < $iVY Then $iY = $iVY
	If $iX > $iVX + $iVW - 1 Then $iX = $iVX + $iVW - 1
	If $iY > $iVY + $iVH - 1 Then $iY = $iVY + $iVH - 1
	Local $iDenX = $iVW - 1
	Local $iDenY = $iVH - 1
	If $iDenX < 1 Then $iDenX = 1
	If $iDenY < 1 Then $iDenY = 1
	Local $iNormX = Int(($iX - $iVX) * 65535 / $iDenX)
	Local $iNormY = Int(($iY - $iVY) * 65535 / $iDenY)
	; MOUSEEVENTF_MOVE 0x0001 | MOUSEEVENTF_ABSOLUTE 0x8000 | MOUSEEVENTF_VIRTUALDESK 0x4000
	DllCall("user32.dll", "none", "mouse_event", "dword", BitOR(0x0001, 0x8000, 0x4000), "dword", $iNormX, "dword", $iNormY, "dword", 0, "ulong_ptr", 0)
EndFunc   ;==>_MouseAbsMove

Func _GlideTo($iTX, $iTY, $iSpeed)
	Local $aP = _CursorPos()
	Local $iSteps = 1
	Local $iDelay = 0
	If $iSpeed > 0 Then
		$iSteps = 25
		$iDelay = Int($iSpeed / 5)
		If $iDelay < 1 Then $iDelay = 1
	EndIf
	For $i = 1 To $iSteps
		_MouseAbsMove($aP[0] + Int(($iTX - $aP[0]) * $i / $iSteps), $aP[1] + Int(($iTY - $aP[1]) * $i / $iSteps))
		If $iDelay > 0 Then Sleep($iDelay)
	Next
EndFunc   ;==>_GlideTo

Func _KeyTap()
	; VK_F15 = 0x7E, KEYEVENTF_KEYUP = 0x0002
	DllCall("user32.dll", "none", "keybd_event", "byte", 0x7E, "byte", 0, "dword", 0, "ulong_ptr", 0)
	Sleep(20)
	DllCall("user32.dll", "none", "keybd_event", "byte", 0x7E, "byte", 0, "dword", 2, "ulong_ptr", 0)
EndFunc   ;==>_KeyTap

Func _DoNudge()
	Switch $g_iAwakeMode
		Case 2
			Local $aHome = _CursorPos()
			_MouseAbsMove($aHome[0] + $g_iNudgePx, $aHome[1])
			Sleep(60)
			_MouseAbsMove($aHome[0], $aHome[1])
		Case 3
			_KeyTap()
		Case 4
			Local $aWA = _ActiveMonitorWorkArea()
			Local $iRX = Random($aWA[0] + 40, $aWA[2] - 40, 1)
			Local $iRY = Random($aWA[1] + 40, $aWA[3] - 40, 1)
			_GlideTo($iRX, $iRY, $g_iMoveSpeed)
	EndSwitch
	; Let Windows register our own input, then adopt it as the "known" tick
	; so it is not mistaken for the user.
	Sleep(40)
	$g_iKnownInputTick = _GetInputTick()
	$g_aLastPos = _CursorPos()
	$g_hIdle = TimerInit()
	$g_hNudgeStamp = TimerInit()
	$g_iNudges += 1
	_LogVerbose("Nudge #" & $g_iNudges & " mode=" & $g_iAwakeMode)
EndFunc   ;==>_DoNudge

Func _TestNudge()
	If $g_iAwakeMode < 2 Then Return
	_DoNudge()
	$g_sAwakeState = "Test nudge sent"
	_UpdateActivityUI(True)
EndFunc   ;==>_TestNudge

Func _UpdateActivityUI($bForce)
	; Status bar (always)
	Local $sBar
	If $g_iAwakeMode = 0 Or Not _KeepAwakeActive() Then
		$sBar = "Keep awake: off"
	Else
		$sBar = "Keep awake: " & $g_aAwakeName[$g_iAwakeMode]
	EndIf
	If $sBar <> $g_sStatusLast Then
		$g_sStatusLast = $sBar
		_GUICtrlStatusBar_SetText($StatusBar, $sBar, 1)
	EndIf

	; Live panel only while its tab is visible
	If GUICtrlRead($Tab_Ctl) <> 1 Then Return
	Local $iIdle = Int(TimerDiff($g_hIdle) / 1000)
	Local $iPct = 0
	If $g_iIdleSec > 0 Then $iPct = Int($iIdle * 100 / $g_iIdleSec)
	If $iPct > 100 Then $iPct = 100
	Local $sKey = $iIdle & "|" & $g_sLastInputKind & "|" & $g_iNudges & "|" & $g_sAwakeState
	If Not $bForce And $sKey = $g_sActivityLast Then Return
	$g_sActivityLast = $sKey
	GUICtrlSetData($Lbl_IdleVal, $iIdle & " s")
	GUICtrlSetData($Progress_Idle, $iPct)
	GUICtrlSetData($Lbl_LastInput, "Last input: " & $g_sLastInputKind)
	GUICtrlSetData($Lbl_Nudges, "Nudges sent this session: " & $g_iNudges)
	GUICtrlSetData($Lbl_AwakeState, $g_sAwakeState)
EndFunc   ;==>_UpdateActivityUI

; =============================================================================
;  FLOATING WARNING (toast) - created once, moved and re-rendered as needed
; =============================================================================

Func _CreateToast()
	$g_hToast = GUICreate("Shutdown warning", $TOAST_W, $TOAST_H, 0, 0, $WS_POPUP, BitOR($WS_EX_TOPMOST, $WS_EX_TOOLWINDOW))
	$g_idToastPic = GUICtrlCreatePic("", 0, 0, $TOAST_W, $TOAST_H)
	GUICtrlSetState(-1, $GUI_DISABLE)
	$g_idToastIcon = GUICtrlCreatePic("", 18, 16, 32, 32)
	GUICtrlSetState(-1, $GUI_DISABLE)
	; Invisible drag handle over the text area only (it never overlaps the buttons).
	GUICtrlCreateLabel("", 0, 0, $TOAST_W - 34, 88, -1, $GUI_WS_EX_PARENTDRAG)
	GUICtrlSetBkColor(-1, $GUI_BKCOLOR_TRANSPARENT)

	; Real push buttons (more reliable than clickable labels).
	$g_idToastClose = GUICtrlCreateButton("X", $TOAST_W - 30, 6, 22, 22)
	$g_idToastCancel = GUICtrlCreateButton("STOP - cancel the action", 14, 92, 176, 30)
	GUICtrlSetFont(-1, 9, 700, 0, "Segoe UI")
	GUICtrlSetColor(-1, $C_WHITE)
	GUICtrlSetBkColor(-1, $C_RED)
	$g_idToastSnooze = GUICtrlCreateButton("Snooze +5 min", 198, 92, 168, 30)
	GUICtrlSetFont(-1, 9, 700, 0, "Segoe UI")

	; Icon (scaled to 32x32), drawn once.
	If $g_hImageIcon Then
		Local $aDim = _GDIPlus_ImageGetDimension($g_hImageIcon)
		Local $fMax = $aDim[0]
		If $aDim[1] > $fMax Then $fMax = $aDim[1]
		If $fMax > 0 Then
			Local $fScale = 32 / $fMax
			Local $hScaled = _GDIPlus_ImageScale($g_hImageIcon, $fScale, $fScale)
			Local $hBmpGDI = _GDIPlus_BitmapCreateHBITMAPFromBitmap($hScaled)
			_GdiDelete(GUICtrlSendMsg($g_idToastIcon, $STM_SETIMAGE, $IMAGE_BITMAP, $hBmpGDI))
			_GDIPlus_BitmapDispose($hScaled)
			_GdiDelete($hBmpGDI)
		EndIf
	EndIf

	; The picture controls repaint themselves over overlapping siblings unless clipped.
	_AddClipSiblings($g_idToastPic)
	_AddClipSiblings($g_idToastIcon)
	_AddClipSiblings($g_idToastCancel)
	_AddClipSiblings($g_idToastSnooze)
	_AddClipSiblings($g_idToastClose)
	_BringToTop($g_idToastCancel)
	_BringToTop($g_idToastSnooze)
	_BringToTop($g_idToastClose)

	WinSetTrans($g_hToast, "", 235)
	GUISetState(@SW_HIDE, $g_hToast)
	_RenderToast("This device will shut down soon...", "00:00:00", 0, 99)
EndFunc   ;==>_CreateToast

Func _RenderToast($sTitle, $sHMS, $iPct, $iSecLeft)
	Local $iAccent = 0xFFFF8A00
	If $iSecLeft <= 10 Then $iAccent = 0xFFFF4D4D
	If $iPct < 0 Then $iPct = 0
	If $iPct > 100 Then $iPct = 100

	Local $hBmp = _GDIPlus_BitmapCreateFromScan0($TOAST_W, $TOAST_H)
	Local $hGfx = _GDIPlus_ImageGetGraphicsContext($hBmp)
	_GDIPlus_GraphicsSetSmoothingMode($hGfx, 4)
	_GDIPlus_GraphicsSetTextRenderingHint($hGfx, 5)
	_GDIPlus_GraphicsClear($hGfx, 0xFF14213D)

	Local $hBrushAccent = _GDIPlus_BrushCreateSolid($iAccent)
	Local $hBrushTitle = _GDIPlus_BrushCreateSolid(0xFFF5F7FA)
	Local $hBrushMuted = _GDIPlus_BrushCreateSolid(0xFF9FB0C8)
	Local $hBrushTrack = _GDIPlus_BrushCreateSolid(0xFF2A3B5C)
	Local $hFamily = _GDIPlus_FontFamilyCreate("Segoe UI")
	Local $hFontTitle = _GDIPlus_FontCreate($hFamily, 15, 1)
	Local $hFontSmall = _GDIPlus_FontCreate($hFamily, 12, 0)
	Local $hFontBig = _GDIPlus_FontCreate($hFamily, 28, 1)
	Local $hFormat = _GDIPlus_StringFormatCreate()

	; Accent bar on the left edge
	_GDIPlus_GraphicsFillRect($hGfx, 0, 0, 5, $TOAST_H, $hBrushAccent)

	Local $tLayout = _GDIPlus_RectFCreate(62, 10, $TOAST_W - 100, 24)
	_GDIPlus_GraphicsDrawStringEx($hGfx, $sTitle, $hFontTitle, $tLayout, $hFormat, $hBrushTitle)
	$tLayout = _GDIPlus_RectFCreate(62, 34, 180, 18)
	_GDIPlus_GraphicsDrawStringEx($hGfx, "Time remaining", $hFontSmall, $tLayout, $hFormat, $hBrushMuted)
	$tLayout = _GDIPlus_RectFCreate(62, 48, 260, 42)
	_GDIPlus_GraphicsDrawStringEx($hGfx, $sHMS, $hFontBig, $tLayout, $hFormat, $hBrushAccent)

	; Thin progress bar along the bottom edge
	_GDIPlus_GraphicsFillRect($hGfx, 5, $TOAST_H - 5, $TOAST_W - 5, 5, $hBrushTrack)
	_GDIPlus_GraphicsFillRect($hGfx, 5, $TOAST_H - 5, Int(($TOAST_W - 5) * $iPct / 100), 5, $hBrushAccent)

	Local $hBmpGDI = _GDIPlus_BitmapCreateHBITMAPFromBitmap($hBmp)
	_GdiDelete(GUICtrlSendMsg($g_idToastPic, $STM_SETIMAGE, $IMAGE_BITMAP, $hBmpGDI))
	_GdiDelete($hBmpGDI)

	_GDIPlus_BrushDispose($hBrushAccent)
	_GDIPlus_BrushDispose($hBrushTitle)
	_GDIPlus_BrushDispose($hBrushMuted)
	_GDIPlus_BrushDispose($hBrushTrack)
	_GDIPlus_FontDispose($hFontTitle)
	_GDIPlus_FontDispose($hFontSmall)
	_GDIPlus_FontDispose($hFontBig)
	_GDIPlus_FontFamilyDispose($hFamily)
	_GDIPlus_StringFormatDispose($hFormat)
	_GDIPlus_GraphicsDispose($hGfx)
	_GDIPlus_BitmapDispose($hBmp)

	; Redraw the buttons so the background picture can never leave them hidden.
	_RedrawCtrl($g_idToastCancel)
	_RedrawCtrl($g_idToastSnooze)
	_RedrawCtrl($g_idToastClose)
EndFunc   ;==>_RenderToast

; Adds WS_CLIPSIBLINGS so a control is never painted over (or paints over) its neighbours.
Func _AddClipSiblings($idCtrl)
	Local $hCtl = GUICtrlGetHandle($idCtrl)
	If Not $hCtl Then Return
	Local $aStyle = DllCall("user32.dll", "long", "GetWindowLongW", "hwnd", $hCtl, "int", -16)
	If @error Then Return
	DllCall("user32.dll", "long", "SetWindowLongW", "hwnd", $hCtl, "int", -16, "long", BitOR($aStyle[0], 0x04000000))
EndFunc   ;==>_AddClipSiblings

; Moves a control to the top of its window's z-order (HWND_TOP = 0).
Func _BringToTop($idCtrl)
	Local $hCtl = GUICtrlGetHandle($idCtrl)
	If Not $hCtl Then Return
	; SWP_NOSIZE 0x1 | SWP_NOMOVE 0x2 | SWP_NOACTIVATE 0x10 | SWP_FRAMECHANGED 0x20
	DllCall("user32.dll", "bool", "SetWindowPos", "hwnd", $hCtl, "hwnd", 0, "int", 0, "int", 0, "int", 0, "int", 0, "uint", 0x33)
EndFunc   ;==>_BringToTop

Func _RedrawCtrl($idCtrl)
	Local $hCtl = GUICtrlGetHandle($idCtrl)
	If Not $hCtl Then Return
	; RDW_INVALIDATE 0x1 | RDW_UPDATENOW 0x100
	DllCall("user32.dll", "bool", "RedrawWindow", "hwnd", $hCtl, "ptr", 0, "ptr", 0, "uint", 0x101)
EndFunc   ;==>_RedrawCtrl

Func _ShowToast()
	Local $aWA = _ActiveMonitorWorkArea()
	WinMove($g_hToast, "", $aWA[2] - $TOAST_W - 16, $aWA[3] - $TOAST_H - 16)
	GUISetState(@SW_SHOWNOACTIVATE, $g_hToast)
	$g_bToastVisible = True
EndFunc   ;==>_ShowToast

Func _HideToast()
	If Not $g_bToastVisible Then Return
	GUISetState(@SW_HIDE, $g_hToast)
	$g_bToastVisible = False
EndFunc   ;==>_HideToast

; =============================================================================
;  SINGLE-INSTANCE HELPERS
; =============================================================================

Func _CheckSingleInstance()
	; Create/open the auto-reset event BEFORE acquiring the mutex, so a restore
	; request received while the first instance is still starting is not lost.
	Local $aEvent = DllCall("kernel32.dll", "handle", "CreateEventW", _
			"ptr", 0, "bool", False, "bool", False, "wstr", $g_sRestoreEvent)
	If @error Then Exit 1
	If $aEvent[0] = 0 Then Exit 1
	$g_hRestoreEvent = $aEvent[0]

	Local $aMutex = DllCall("kernel32.dll", "handle", "CreateMutexW", _
			"ptr", 0, "bool", False, "wstr", $g_sInstanceMutex)
	If @error Then Exit 1
	If $aMutex[0] = 0 Then Exit 1
	$g_hInstanceMutex = $aMutex[0]

	; Atomic, non-blocking acquisition: only one process can own this mutex.
	; WAIT_OBJECT_0 (0) or WAIT_ABANDONED (0x80) means we now own it.
	; WAIT_TIMEOUT (0x102) means another instance is already running.
	Local $aWait = DllCall("kernel32.dll", "dword", "WaitForSingleObject", _
			"handle", $g_hInstanceMutex, "dword", 0)
	If @error Then Exit 1
	Switch $aWait[0]
		Case 0, 0x80
			; Keep ownership and both handles for the entire process lifetime.
			Return
		Case 0x102
			; Ask the original instance to restore its own main window, then exit.
			Local $aSignal = DllCall("kernel32.dll", "bool", "SetEvent", "handle", $g_hRestoreEvent)
			If @error Then Exit 1
			If Not $aSignal[0] Then Exit 1
			Exit 0
		Case Else
			; Fail closed: do not start without a valid single-instance lock.
			Exit 1
	EndSwitch
EndFunc   ;==>_CheckSingleInstance

Func _CheckRestoreRequest()
	; A zero-timeout wait never blocks the GUI or the countdown.
	Local $aWait = DllCall("kernel32.dll", "dword", "WaitForSingleObject", _
			"handle", $g_hRestoreEvent, "dword", 0)
	If @error Then Return
	If $aWait[0] = 0 Then _ShowMainWindow()
EndFunc   ;==>_CheckRestoreRequest
