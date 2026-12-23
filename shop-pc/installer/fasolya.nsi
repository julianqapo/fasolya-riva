; shop-pc/installer/fasolya.nsi — Setup.exe for Windows (CLAUDE.md section 2, Installation and pairing), built by build.ts
; with makensis: -DVERSION=1.0.0 -DSTAGE=<staging folder> -DOUT=<Setup.exe>. It:
;   - checks the PC first (64-bit Windows; the minimum shop PC: 4 GB of memory, 64 GB on an SSD) and warns "This PC is too
;     weak" before installing (the person may still go on);
;   - installs Microsoft's Visual C++ files PostgreSQL needs (a clean Windows does not have them), before anything else changes;
;   - puts Node.js, PostgreSQL, the launcher and WinSW in Program Files\Fasolya, and this version in
;     ProgramData\Fasolya\versions\<version>; the data folder answers SYSTEM and administrators only (config.env holds the
;     database passwords);
;   - runs the first-run setup (first-run.ts: PostgreSQL as its own service, the database, the program as the service
;     "Fasolya", the firewall rule), then opens the setup page, http://localhost:3400/setup/;
;   - can be run again to repair: the data and the passwords are kept;
;   - has Fasolya's logo on Setup.exe, its pages, the desktop shortcut and in Windows' list of apps (owner, 2026-12-22; windows/, made by
;     shared/ui/brand/make.py). Why: a file and a shortcut with a stranger's icon look like the wrong program.
; The uninstaller removes the program and its services; the business's data stays unless the person asks to delete it
; (changes that never reached the cloud would be lost).
Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"

Name "Fasolya"
OutFile "${OUT}"
InstallDir "$PROGRAMFILES64\Fasolya"
RequestExecutionLevel admin
SetCompressor /SOLID lzma
BrandingText "Fasolya ${VERSION}"
VIProductVersion "${VERSION}.0"
VIAddVersionKey /LANG=1033 "ProductName" "Fasolya shop PC"
VIAddVersionKey /LANG=1033 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=1033 "CompanyName" "Fasolya"
VIAddVersionKey /LANG=1033 "FileDescription" "Fasolya shop PC setup"
VIAddVersionKey /LANG=1033 "LegalCopyright" "Fasolya"

; $APPDATA is ProgramData once SetShellVarContext all has run (.onInit, each section)
!define DATA "$APPDATA\Fasolya"
!define SETUP_PAGE "http://localhost:3400/setup/"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\Fasolya"

!define MUI_ICON "windows\fasolya.ico"
!define MUI_UNICON "windows\fasolya.ico"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "windows\header.bmp"
!define MUI_HEADERIMAGE_BITMAP_RTL "windows\header-rtl.bmp"
!define MUI_WELCOMEFINISHPAGE_BITMAP "windows\side.bmp"
!define MUI_WELCOMEPAGE_TITLE "$(WelcomeTitle)"
!define MUI_WELCOMEPAGE_TEXT "$(WelcomeText)"
!define MUI_FINISHPAGE_TITLE "$(FinishTitle)"
!define MUI_FINISHPAGE_TEXT "$(FinishText)"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN
!define MUI_FINISHPAGE_RUN_FUNCTION OpenSetupPage
!define MUI_FINISHPAGE_RUN_TEXT "$(OpenSetup)"
!define MUI_PAGE_CUSTOMFUNCTION_SHOW KeepWelcomeLogo
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_SHOW KeepFinishLogo
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Arabic"
!insertmacro MUI_LANGUAGE "English"

; the installer's own words, in Arabic (the app's default) and English
LangString WelcomeTitle ${LANG_ENGLISH} "Install Fasolya on this PC"
LangString WelcomeTitle ${LANG_ARABIC} "تثبيت فاصوليا على هذا الحاسوب"
LangString WelcomeText ${LANG_ENGLISH} "This makes this computer your shop PC. Your tablets work through it, and your tickets print from it.$\r$\n$\r$\nIt takes a few minutes. Keep this PC on until it is done."
LangString WelcomeText ${LANG_ARABIC} "يصبح هذا الحاسوب حاسوب محلك. تعمل أجهزتك اللوحية من خلاله، وتُطبع تذاكرك منه.$\r$\n$\r$\nيستغرق ذلك بضع دقائق. أبقِ الحاسوب يعمل حتى ينتهي."
LangString FinishTitle ${LANG_ENGLISH} "Fasolya is installed"
LangString FinishTitle ${LANG_ARABIC} "تم تثبيت فاصوليا"
LangString FinishText ${LANG_ENGLISH} "Next, connect this PC to your business. You can open this page any time from the Fasolya icon on the desktop."
LangString FinishText ${LANG_ARABIC} "الآن اربط هذا الحاسوب بعملك. يمكنك فتح هذه الصفحة في أي وقت من أيقونة فاصوليا على سطح المكتب."
LangString Need64 ${LANG_ENGLISH} "Fasolya needs 64-bit Windows 10 or 11."
LangString Need64 ${LANG_ARABIC} "يحتاج فاصوليا إلى ويندوز 10 أو 11 بنظام 64 بت."
LangString TooWeak ${LANG_ENGLISH} "This PC is too weak:$\r$\n$0$\r$\nA shop PC needs 4 GB of memory and 64 GB on an SSD. Orders may be slow at the busiest hour.$\r$\n$\r$\nInstall anyway?"
LangString TooWeak ${LANG_ARABIC} "هذا الحاسوب ضعيف:$\r$\n$0$\r$\nيحتاج حاسوب المحل إلى ذاكرة 4 غيغابايت و64 غيغابايت على قرص SSD. قد تتأخر الطلبات في وقت الذروة.$\r$\n$\r$\nهل تريد التثبيت رغم ذلك؟"
LangString LowMemory ${LANG_ENGLISH} "- less than 4 GB of memory"
LangString LowMemory ${LANG_ARABIC} "- ذاكرة أقل من 4 غيغابايت"
LangString SmallDisk ${LANG_ENGLISH} "- a disk smaller than 64 GB"
LangString SmallDisk ${LANG_ARABIC} "- قرص أصغر من 64 غيغابايت"
LangString OldDisk ${LANG_ENGLISH} "- an old hard disk, not an SSD"
LangString OldDisk ${LANG_ARABIC} "- قرص صلب قديم وليس SSD"
LangString SettingUp ${LANG_ENGLISH} "Setting up the database and the Fasolya service. This takes a minute..."
LangString SettingUp ${LANG_ARABIC} "جارٍ إعداد قاعدة البيانات وخدمة فاصوليا. يستغرق ذلك دقيقة..."
LangString SetupFailed ${LANG_ENGLISH} "Fasolya could not finish setting up this PC (code $0). Run Setup again; if it fails again, contact support@fasolya.com with the file:$\r$\n${DATA}\logs\first-run.log"
LangString SetupFailed ${LANG_ARABIC} "لم يستطع فاصوليا إكمال إعداد هذا الحاسوب (الرمز $0). شغّل التثبيت مرة أخرى، وإن فشل تواصل مع support@fasolya.com وأرسل الملف:$\r$\n${DATA}\logs\first-run.log"
LangString VcFailed ${LANG_ENGLISH} "Windows could not install a Microsoft component the database needs (code $0). Restart this PC and run Setup again; if it fails again, contact support@fasolya.com with this code."
LangString VcFailed ${LANG_ARABIC} "لم يستطع ويندوز تثبيت مكوّن من مايكروسوفت تحتاجه قاعدة البيانات (الرمز $0). أعد تشغيل الحاسوب وشغّل التثبيت مرة أخرى، وإن فشل تواصل مع support@fasolya.com وأرسل هذا الرمز."
LangString OpenSetup ${LANG_ENGLISH} "Open the setup page to connect this PC to your business"
LangString OpenSetup ${LANG_ARABIC} "افتح صفحة الإعداد لربط هذا الحاسوب بعملك"
LangString DeleteData ${LANG_ENGLISH} "Also delete this PC's data (its copy of the business, its passwords and photos)?$\r$\n$\r$\nChanges that never reached the cloud are lost for good."
LangString DeleteData ${LANG_ARABIC} "هل تحذف أيضاً بيانات هذا الحاسوب (نسخته من العمل وكلمات المرور والصور)؟$\r$\n$\r$\nالتغييرات التي لم تصل إلى السحابة تضيع نهائياً."

; in Arabic Windows draws a window's contents as in a mirror, pictures too: the logo's F would face the wrong way. Each picture is told
; to draw as it is (its extended style without "right to left"); in English nothing changes
Function KeepWelcomeLogo
  System::Call "user32::SetWindowLong(p $mui.WelcomePage.Image, i -20, i 0)"
  GetDlgItem $R0 $HWNDPARENT 1046
  System::Call "user32::SetWindowLong(p R0, i -20, i 0)"
FunctionEnd
Function KeepFinishLogo
  System::Call "user32::SetWindowLong(p $mui.FinishPage.Image, i -20, i 0)"
FunctionEnd

Function .onInit
  SetShellVarContext all
  ${IfNot} ${RunningX64}
    MessageBox MB_ICONSTOP "$(Need64)"
    Abort
  ${EndIf}
  SetRegView 64
  ; the minimum shop PC: memory (GlobalMemoryStatusEx), the system disk's size, and whether it is an old hard disk
  StrCpy $0 ""
  System::Alloc 64
  Pop $1
  System::Call "*$1(i 64)"
  System::Call "kernel32::GlobalMemoryStatusEx(p r1)"
  System::Call "*$1(i, i, l .r2)"
  System::Free $1
  System::Int64Op $2 / 1048576
  Pop $2
  ${If} $2 < 3600
    StrCpy $0 "$0$(LowMemory)$\r$\n"
  ${EndIf}
  ${DriveSpace} "$WINDIR" "/D=T /S=G" $3
  ${If} $3 < 60
    StrCpy $0 "$0$(SmallDisk)$\r$\n"
  ${EndIf}
  nsExec::ExecToStack 'powershell -NoProfile -NonInteractive -Command "(Get-PhysicalDisk -DeviceNumber (Get-Partition -DriveLetter $WINDIR.Substring(0,1)).DiskNumber).MediaType"'
  Pop $4
  Pop $5
  ${If} $5 == "HDD$\r$\n"
    StrCpy $0 "$0$(OldDisk)$\r$\n"
  ${EndIf}
  ${If} $0 != ""
    MessageBox MB_ICONEXCLAMATION|MB_YESNO|MB_DEFBUTTON2 "$(TooWeak)" IDYES +2
    Abort
  ${EndIf}
FunctionEnd

Section "Fasolya"
  SetShellVarContext all
  SetRegView 64
  ; Microsoft's Visual C++ files, first: when Windows refuses them, a shop PC that already works was not touched yet.
  ; 1638: a newer one is here already; 3010: installed, a restart finishes it. Files already here: nothing changes
  DetailPrint "$(SettingUp)"
  InitPluginsDir
  File "/oname=$PLUGINSDIR\vc_redist.x64.exe" "${STAGE}\vc_redist.x64.exe"
  StrCpy $0 "not started"
  ExecWait '"$PLUGINSDIR\vc_redist.x64.exe" /install /quiet /norestart' $0
  ${If} $0 != 0
  ${AndIf} $0 != 1638
  ${AndIf} $0 != 3010
    MessageBox MB_ICONSTOP "$(VcFailed)"
    Abort
  ${EndIf}
  ; a repair or a newer Setup: the running program stops first (it finishes the tickets it is printing).
  ; "stopwait", never "stop": that one only asks and returns at once, and Windows refuses to replace a file in use
  IfFileExists "$INSTDIR\FasolyaService.exe" 0 +2
    nsExec::Exec '"$INSTDIR\FasolyaService.exe" stopwait'
  ; and PostgreSQL, whose program files may be about to be replaced (Windows refuses to replace a file in use); first-run
  ; starts it again
  nsExec::Exec 'net stop FasolyaPostgreSQL'
  SetOutPath "$INSTDIR"
  File /r /x version /x vc_redist.x64.exe "${STAGE}\*.*"
  File "windows\fasolya.ico"
  ; the data folder: SYSTEM and administrators only (its config.env holds the database passwords)
  CreateDirectory "${DATA}\versions\${VERSION}"
  CreateDirectory "${DATA}\logs"
  nsExec::Exec 'icacls "${DATA}" /inheritance:r /grant:r *S-1-5-18:(OI)(CI)F *S-1-5-32-544:(OI)(CI)F /Q'
  SetOutPath "${DATA}\versions\${VERSION}"
  File /r "${STAGE}\version\*.*"
  DetailPrint "$(SettingUp)"
  nsExec::ExecToLog 'cmd /c ""$INSTDIR\node\node.exe" "${DATA}\versions\${VERSION}\shop-pc\installer\first-run.ts" windows "$INSTDIR" "${DATA}" ${VERSION} > "${DATA}\logs\first-run.log" 2>&1"'
  Pop $0
  ${If} $0 != 0
    MessageBox MB_ICONSTOP "$(SetupFailed)"
    Abort
  ${EndIf}
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayName" "Fasolya shop PC"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\fasolya.ico"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "Publisher" "Fasolya"
  WriteRegStr HKLM "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKLM "${UNINSTALL_KEY}" "URLInfoAbout" "https://fasolya.com"
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINSTALL_KEY}" "NoRepair" 1
  ; the setup page, one click from the desktop, with Fasolya's logo; without an icon of its own Windows shows the browser's
  WriteINIStr "$DESKTOP\Fasolya shop PC.url" "InternetShortcut" "URL" "${SETUP_PAGE}"
  WriteINIStr "$DESKTOP\Fasolya shop PC.url" "InternetShortcut" "IconFile" "$INSTDIR\fasolya.ico"
  WriteINIStr "$DESKTOP\Fasolya shop PC.url" "InternetShortcut" "IconIndex" "0"
  ; a PC that had the old shortcut keeps its picture in memory: Windows is told that icons changed (SHCNE_ASSOCCHANGED)
  System::Call "shell32::SHChangeNotify(i 0x08000000, i 0, p 0, p 0)"
SectionEnd

Function OpenSetupPage
  ExecShell "open" "${SETUP_PAGE}"
FunctionEnd

Section "Uninstall"
  SetShellVarContext all
  SetRegView 64
  nsExec::Exec '"$INSTDIR\FasolyaService.exe" stopwait'
  nsExec::Exec '"$INSTDIR\FasolyaService.exe" uninstall'
  nsExec::Exec 'net stop FasolyaPostgreSQL'
  nsExec::Exec '"$INSTDIR\pgsql\bin\pg_ctl.exe" unregister -N FasolyaPostgreSQL'
  nsExec::Exec 'netsh advfirewall firewall delete rule name=Fasolya'
  Delete "$DESKTOP\Fasolya shop PC.url"
  DeleteRegKey HKLM "${UNINSTALL_KEY}"
  RMDir /r "$INSTDIR"
  MessageBox MB_ICONEXCLAMATION|MB_YESNO|MB_DEFBUTTON2 "$(DeleteData)" IDNO +2
    RMDir /r "${DATA}"
SectionEnd
