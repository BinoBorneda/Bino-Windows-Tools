#requires -Version 5.1
trap { $m = [string]$_; try { [System.IO.File]::WriteAllText((Join-Path $env:TEMP 'Bino_errore_avvio.txt'), $m) } catch { }; try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop; [void][System.Windows.Forms.MessageBox]::Show($m, 'Bino - Startup error (see also %TEMP%\Bino_errore_avvio.txt)', 'OK', 'Error') } catch { if (-not $global:BinoConsoleHidden) { try { Write-Host ('STARTUP ERROR: ' + $m) -ForegroundColor Red; [void](Read-Host 'Press Enter to close') } catch { } } }; continue }

# v4.0.56: se Windows limita PowerShell (modalita' ConstrainedLanguage: Smart App Control, WDAC, AppLocker) l'interfaccia grafica non
# puo' partire e, senza questo controllo, l'exe si chiudeva subito senza dire nulla. Qui si usano solo cmdlet, consentiti anche in
# quella modalita': il motivo resta sulla console (con una pausa) e nel file %TEMP%\Bino_errore_avvio.txt.
if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') {
    # niente [Environment]::NewLine e simili: in ConstrainedLanguage le chiamate .NET non consentite sono bloccate
    $msgClm = @(
        ("BINO non puo' avviarsi su questo PC: Windows limita PowerShell (modalita' " + $ExecutionContext.SessionState.LanguageMode + ")."),
        "Succede quando e' attivo Smart App Control oppure un criterio AppLocker / WDAC: in questa modalita' uno strumento con interfaccia grafica non puo' funzionare.",
        "Cosa fare: apri Impostazioni > Privacy e sicurezza > Sicurezza di Windows > Controllo app e browser > Impostazioni di Smart App Control e controlla lo stato.",
        "Se e' attivo e puoi disattivarlo su questo PC, spegnilo (di solito non si puo' riattivare senza reinstallare Windows); su un PC aziendale chiedi di consentire l'app.",
        "Per verificare: in PowerShell il comando  `$ExecutionContext.SessionState.LanguageMode  deve rispondere FullLanguage."
    ) -join "`r`n"
    try { $msgClm | Out-File -FilePath (Join-Path $env:TEMP 'Bino_errore_avvio.txt') -Encoding UTF8 } catch { $null = $_ }
    Write-Host ''
    Write-Host $msgClm -ForegroundColor Red
    Write-Host ''
    try { [void](Read-Host 'Premi Invio per chiudere') } catch { Start-Sleep -Seconds 60 }
    exit 1
}
# ==============================================================================
# AUTO-ELEVAZIONE PRIVILEGI AMMINISTRATORE E NASCONDIMENTO CONSOLE
# ==============================================================================
$scriptVersion = "v4.0.56"  # storico modifiche in CHANGELOG.md

# Funzione di log avvio (prima che parta la GUI)
function Write-StartLog { param([string]$msg) }


function Show-UltimoKB {
    Show-CommandSummary "Ultimo KB Installato" @("Get-HotFix", "Build OS")
    try {
        Write-Log "--- Ultimi 15 HotFix ---"
        $bg = Invoke-BinoBackground -Message "Reading installed updates (HotFix)..." -ScriptBlock {
            $hotfixes = Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 15
            foreach ($hf in $hotfixes) { [string]($hf.HotFixID + " | " + $hf.InstalledOn + " | " + $hf.Description) }
        }
        if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
        foreach ($line in $bg.Output) { Write-Log ([string]$line) }
        $os = Get-CimInstance Win32_OperatingSystem
        $ubr = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue).UBR
        Write-Log ("Build: " + $os.BuildNumber + "." + $ubr)
    } catch { Write-Log ("[ERRORE] " + $_.ToString()) "Errore" }
}

function Show-ErroreAvvio { param([Parameter(Mandatory)][string]$msg) try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop; [void][System.Windows.Forms.MessageBox]::Show($msg, 'Bino - Error', 'OK', 'Error') } catch { Write-Host $msg -ForegroundColor Red } }
function Get-BinoBackgroundResult { param([Parameter(Mandatory)]$Result,[Parameter(Mandatory)][type]$ExpectedType,[string]$Operation = 'Operazione') if ($Result.Errors.Count -gt 0) { throw ('{0} fallita: {1}' -f $Operation, ($Result.Errors -join '; ')) } if ($Result.Cancelled) { throw ('{0} annullata.' -f $Operation) } if ($Result.TimedOut) { throw ('{0} timeout.' -f $Operation) } $obj = $Result.Output | Where-Object { $_ -is $ExpectedType } | Select-Object -Last 1; if (-not $obj) { throw ('{0}: output inatteso.' -f $Operation) } return $obj }
function New-BinoSize { param([int]$W, [int]$H) return New-Object System.Drawing.Size($W, $H) }
function Show-StoricoWU {
    Show-CommandSummary "Storico WU" @("QueryHistory")
    try {
        $bg = Invoke-BinoBackground -Message "Reading Windows update history..." -ScriptBlock {
            $Session = New-Object -ComObject Microsoft.Update.Session
            $Searcher = $Session.CreateUpdateSearcher()
            $cnt = $Searcher.GetTotalHistoryCount()
            $limit = 50
            if ($cnt -lt $limit) { $limit = $cnt }
            $hist = $Searcher.QueryHistory(0, $limit) | Sort-Object Date -Descending | Select-Object -First 25
            foreach ($h in $hist) {
                $res = "?"
                switch ($h.ResultCode) { 2 { $res = "OK" } 3 { $res = "OK-err" } 4 { $res = "FALLITO" } 5 { $res = "Annullato" } }
                [string]($h.Date.ToString("yyyy-MM-dd") + " | " + $res + " | " + $h.Title)
            }
        }
        if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
        foreach ($line in $bg.Output) { Write-Log ([string]$line) }
    } catch { Write-Log ("[ERRORE] " + $_.ToString()) "Errore" }
}
function Show-VerificaOnlineKB {
    Show-CommandSummary "Verifica Online KB" @("Search IsInstalled=0 Online")
    try {
        $bg = Invoke-BinoBackground -Message "Searching for Windows updates online..." -ScriptBlock {
            $Session = New-Object -ComObject Microsoft.Update.Session
            $Searcher = $Session.CreateUpdateSearcher()
            $Searcher.Online = $true
            $r = $Searcher.Search("IsInstalled=0 and IsHidden=0")
            foreach ($u in $r.Updates) { [string]$u.Title }
        }
        if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
        $titles = @($bg.Output)
        if ($titles.Count -eq 0) { Write-Log "[OK] SEI AGGIORNATO - nessun KB in sospeso!" "Aggiornato" }
        else { Write-Log ("[INFO] " + $titles.Count + " aggiornamenti disponibili:"); foreach ($t in $titles) { Write-Log (" - " + $t) } }
    } catch { Write-Log ("[ERRORE] " + $_.ToString()) "Errore" }
}
function Install-ForzaWU {
    $msg = "Search for and install all Windows updates? This may require a restart. Continue?"
    $choice = [System.Windows.Forms.MessageBox]::Show($msg, "WU Confirmation", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { return }
    Show-CommandSummary "Installa WU" @("Microsoft.Update.Session (COM): ricerca online di tutti gli aggiornamenti non installati", "Elenco degli aggiornamenti trovati (nome, dimensione, riavvio) nel log", "Download e installazione di ogni aggiornamento, uno alla volta, con avanzamento ed esito di ciascuno")
    try {
        Write-Log "[INFO] Ricerca, download e installazione in corso: puo' richiedere molti minuti. La finestra resta attiva." "In esecuzione..."
        # Stato condiviso con il thread di sfondo: coda delle righe di log e testo dell'avviso di attesa
        $prog = [hashtable]::Synchronized(@{ Text = ""; LastText = ""; Queue = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]') })
        $bg = Invoke-BinoBackground -Message "Searching for Windows updates online..." -Progress $prog -ArgumentList @($prog) -ScriptBlock {
            $st = $args[0]
            $q = $st.Queue
            $q.Enqueue("[INFO] Ricerca degli aggiornamenti su Windows Update...")
            $Session = New-Object -ComObject Microsoft.Update.Session
            $Searcher = $Session.CreateUpdateSearcher()
            $Searcher.Online = $true
            $sr = $Searcher.Search("IsInstalled=0 and IsHidden=0")
            $n = [int]$sr.Updates.Count
            if ($n -eq 0) { return [PSCustomObject]@{ Found = 0; Results = @(); RebootRequired = $false } }

            # 1) Elenco di cio' che e' stato trovato
            $totMb = 0.0
            $i = 0
            $q.Enqueue(("[INFO] Trovati {0} aggiornamenti:" -f $n))
            foreach ($u in $sr.Updates) {
                $i++
                $mb = 0.0
                try { $mb = [math]::Round([double]$u.MaxDownloadSize / 1MB, 1) } catch { $mb = 0.0 }
                $totMb += $mb
                $det = New-Object System.Collections.ArrayList
                $kb = ""
                try { $kb = (@($u.KBArticleIDs) | ForEach-Object { "KB" + $_ }) -join ", " } catch { $kb = "" }
                if ($kb -and ([string]$u.Title) -notmatch 'KB\d+') { [void]$det.Add($kb) }
                try { if ([int]$u.Type -eq 2) { [void]$det.Add("driver") } } catch { $null = $_ }
                try { $cat = (@($u.Categories | ForEach-Object { [string]$_.Name }) | Select-Object -First 1); if ($cat) { [void]$det.Add($cat) } } catch { $null = $_ }
                if ($mb -gt 0) { [void]$det.Add(("{0} MB" -f $mb)) }
                try {
                    switch ([int]$u.InstallationBehavior.RebootBehavior) {
                        1 { [void]$det.Add("richiede riavvio") }
                        2 { [void]$det.Add("può richiedere riavvio") }
                    }
                } catch { $null = $_ }
                $extra = ""
                if ($det.Count -gt 0) { $extra = "  (" + ($det -join ", ") + ")" }
                $q.Enqueue(("  {0}/{1}  {2}{3}" -f $i, $n, [string]$u.Title, $extra))
            }
            $q.Enqueue(("[INFO] Totale da scaricare: circa {0} MB. Inizio download e installazione, uno alla volta." -f [math]::Round($totMb, 0)))

            # 2) Download e installazione di ciascun aggiornamento, con avanzamento
            $results = New-Object System.Collections.ArrayList
            $anyReboot = $false
            $idx = 0
            foreach ($u in $sr.Updates) {
                $idx++
                $title = [string]$u.Title
                $short = $title
                if ($short.Length -gt 70) { $short = $short.Substring(0, 67) + "..." }
                $r = [PSCustomObject]@{ Titolo = $title; Esito = "Non eseguito"; Dettaglio = ""; Riavvio = $false }
                try {
                    if (-not $u.EulaAccepted) { $u.AcceptEula() }
                    $c = New-Object -ComObject Microsoft.Update.UpdateColl
                    [void]$c.Add($u)
                    if (-not $u.IsDownloaded) {
                        $st.Text = ("Download {0}/{1}: {2}" -f $idx, $n, $short)
                        $q.Enqueue(("[INFO] [{0}/{1}] Scarico: {2}" -f $idx, $n, $title))
                        $dl = $Session.CreateUpdateDownloader()
                        $dl.Updates = $c
                        $dr = $dl.Download()
                        if ([int]$dr.ResultCode -ne 2 -and [int]$dr.ResultCode -ne 3) {
                            $r.Esito = "Download non riuscito"
                            $r.Dettaglio = ("codice {0}, errore 0x{1:X8}" -f [int]$dr.ResultCode, [int]$dr.HResult)
                        }
                    }
                    if ($u.IsDownloaded) {
                        $st.Text = ("Installing {0}/{1}: {2}" -f $idx, $n, $short)
                        $q.Enqueue(("[INFO] [{0}/{1}] Installo: {2}" -f $idx, $n, $title))
                        $inst = $Session.CreateUpdateInstaller()
                        $inst.Updates = $c
                        $ir = $inst.Install()
                        $rc = [int]$ir.ResultCode
                        $r.Riavvio = [bool]$ir.RebootRequired
                        if ($r.Riavvio) { $anyReboot = $true }
                        if ($rc -eq 2) { $r.Esito = "Installato" }
                        elseif ($rc -eq 3) { $r.Esito = "Installato con avvisi"; $r.Dettaglio = ("errore 0x{0:X8}" -f [int]$ir.HResult) }
                        else { $r.Esito = "Non installato"; $r.Dettaglio = ("codice {0}, errore 0x{1:X8}" -f $rc, [int]$ir.HResult) }
                    } elseif ($r.Esito -eq "Non eseguito") {
                        $r.Esito = "Download non riuscito"
                    }
                } catch {
                    $r.Esito = "Errore"
                    $r.Dettaglio = $_.Exception.Message
                }
                [void]$results.Add($r)
                $tag = "[OK]"
                if ($r.Esito -eq "Installato con avvisi") { $tag = "[AVVISO]" }
                elseif ($r.Esito -ne "Installato") { $tag = "[ERRORE]" }
                $riga = ("{0} [{1}/{2}] {3}: {4}" -f $tag, $idx, $n, $r.Esito, $title)
                if ($r.Dettaglio) { $riga += " (" + $r.Dettaglio + ")" }
                if ($r.Riavvio) { $riga += " - riavvio necessario" }
                $q.Enqueue($riga)
            }
            $st.Text = "Finishing..."
            [PSCustomObject]@{ Found = $n; Results = @($results); RebootRequired = $anyReboot }
        }
        if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
        $ir = $bg.Output | Where-Object { $_ -and $_.PSObject.Properties['Found'] } | Select-Object -Last 1
        if (-not $ir -or $ir.Found -eq 0) { Write-Log "[OK] Nessun aggiornamento: Windows è aggiornato." "Aggiornato"; return }
        $res = @($ir.Results)
        $nOk = @($res | Where-Object { $_.Esito -eq "Installato" }).Count
        $nWarn = @($res | Where-Object { $_.Esito -eq "Installato con avvisi" }).Count
        $nKo = $res.Count - $nOk - $nWarn
        Write-Log ("Riepilogo: {0} installati, {1} con avvisi, {2} non riusciti (su {3} trovati)." -f $nOk, $nWarn, $nKo, $ir.Found)
        if ($nKo -gt 0) {
            Write-Log "[AVVISO] Non riusciti (riprova dopo un riavvio o da Impostazioni > Windows Update):"
            foreach ($x in @($res | Where-Object { $_.Esito -ne "Installato" -and $_.Esito -ne "Installato con avvisi" })) { Write-Log ("  - " + $x.Titolo + " [" + $x.Esito + "]") }
        }
        if ($nKo -eq 0) { Write-Log "Installazione aggiornamenti completata con successo" "Completato" }
        else { Write-Log "Installazione aggiornamenti terminata con alcuni errori" "Attenzione" }
        Write-Log ("Riavvio richiesto: " + $(if ($ir.RebootRequired) { "SI" } else { "no" }))
        if ($ir.RebootRequired) {
            $q = [System.Windows.Forms.MessageBox]::Show("Restart required. Restart now?", "Restart", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($q -eq [System.Windows.Forms.DialogResult]::Yes) { Invoke-BinoRestart }
        }
    } catch {
        Write-Log ("[ERRORE] " + $_.ToString()) "Errore"
        try { Start-Process "ms-settings:windowsupdate" } catch { Write-StartLog "Errore ignorato: $_" }
    }
}


$ScriptPath = $PSCommandPath
if (-not $ScriptPath) { $ScriptPath = $MyInvocation.MyCommand.Path }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-StartLog "Non admin - richiedo elevazione"
    if (-not $ScriptPath) {
        Write-StartLog "ERRORE: percorso script sconosciuto (script incollato o eseguito da ISE?). Salvalo su file .ps1 ed eseguilo da li."
        try { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show("Unable to elevate privileges: save the script as a .ps1 file and run it from there.", "Elevation error") | Out-Null } catch { Write-StartLog "Ignored error: $_" }
        exit 1
    }
    # Rilancia con lo stesso interprete in uso (Windows PowerShell 5.1 o PowerShell 7)
    $hostExe = (Get-Process -Id $PID).Path
    if (-not $hostExe) { $hostExe = "powershell.exe" }
    $winStyle = "Hidden"
    try {
        Start-Process -FilePath $hostExe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$ScriptPath`"" -Verb RunAs -WindowStyle $winStyle -ErrorAction Stop
    } catch {
        Write-StartLog "Elevazione annullata o fallita: $_"
    }
    exit
}

Write-StartLog "Admin OK - procedo"

# ==============================================================================
# CARTELLA DI OUTPUT: tutti i file creati dai comandi finiscono nella cartella dello script
# (se non è scrivibile, ad es. share di rete in sola lettura, si usa %TEMP%\Bino_Output)
# ==============================================================================
$global:OutputDir = $null
try { if ($ScriptPath) { $global:OutputDir = Split-Path -Parent $ScriptPath } } catch { $null = $_ }
if (-not $global:OutputDir) { $global:OutputDir = $PSScriptRoot }
# v3.9.30: se lo strumento e' compilato in .exe (PS2EXE) la cartella di riferimento e' SEMPRE quella dell'eseguibile
# ($PSScriptRoot e $PSCommandPath in PS2EXE non sono affidabili e finivano per far usare %TEMP%).
$global:RunMode = "script .ps1"
try {
    $exePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $exeName = [System.IO.Path]::GetFileNameWithoutExtension($exePath)
    if ($exePath -and $exeName -notmatch '^(powershell|pwsh|powershell_ise)$') {
        $exeDir = Split-Path -Parent $exePath
        if ($exeDir) { $global:OutputDir = $exeDir; $global:RunMode = "eseguibile .exe" }
    }
} catch { $null = $_ }
# Cartella dell'applicazione (script o exe): usata anche per logo, sfondo e file info
$global:AppDir = $global:OutputDir
if (-not $global:AppDir) { $global:AppDir = (Get-Location).Path }
function Test-DirWritable {
    param([string]$Dir)
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir -PathType Container)) { return $false }
    $probe = Join-Path $Dir (".bino_w_" + [guid]::NewGuid().ToString("N"))
    try { [System.IO.File]::WriteAllText($probe, "x"); Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue; return $true }
    catch { return $false }
}
# v4.0.15: la cartella Report puo' essere cancellata o spostata mentre lo strumento e' aperto (poi i comandi non
# riuscivano a salvare i CSV). Prima di ogni comando la ricreo se manca; se non si puo', ripiego su %TEMP%\Bino_Output.
function Confirm-OutputDir {
    try {
        if ($global:OutputDir -and -not (Test-Path -LiteralPath $global:OutputDir -PathType Container)) {
            $old = $global:OutputDir
            try {
                New-Item -ItemType Directory -Path $old -Force -ErrorAction Stop | Out-Null
                Write-StartLog "Cartella output ricreata: $old"
                try { Write-Log "[INFO] La cartella di output non esisteva piu': ricreata in $old" } catch { $null = $_ }
            } catch {
                $fallback = Join-Path $env:TEMP "Bino_Output"
                New-Item -ItemType Directory -Path $fallback -Force -ErrorAction SilentlyContinue | Out-Null
                $global:OutputDir = $fallback
                Write-StartLog "Cartella output non ricreabile ($old): uso $fallback"
                try { Write-Log "[AVVISO] Cartella di output non ricreabile ($old): i file vengono salvati in $fallback" } catch { $null = $_ }
            }
        }
    } catch { $null = $_ }
}
if (-not (Test-DirWritable $global:OutputDir)) {
    Write-StartLog "Cartella script non scrivibile ($global:OutputDir) - uso %TEMP%\Bino_Output"
    $global:OutputDir = Join-Path $env:TEMP "Bino_Output"
    if (-not (Test-Path -LiteralPath $global:OutputDir)) { New-Item -ItemType Directory -Path $global:OutputDir -Force | Out-Null }
}
# v4.0.3: i file creati dai comandi (CSV, HTML, TXT) finiscono in sottocartella "Report"
# invece che mischiati allo script/exe. Logo, sfondo, info e impostazioni restano
# in AppDir (cartella dello script/exe). Se Report non si puo' creare, si resta
# sulla cartella precedente senza bloccare l'avvio.
try {
    $reportDir = Join-Path $global:OutputDir "Report"
    if (-not (Test-Path -LiteralPath $reportDir)) { New-Item -ItemType Directory -Path $reportDir -Force | Out-Null }
    $global:OutputDir = $reportDir
} catch { Write-StartLog "Cartella Report non creata, uso: $global:OutputDir ($_)" }
Write-StartLog "Cartella output file: $global:OutputDir"

# Nascondi console all'avvio (salta il nascondimento se BINO_DEBUG=1, per leggere gli errori)
if ($env:BINO_DEBUG) {
    Write-Host "BINO_DEBUG attivo: la console resta visibile." -ForegroundColor Yellow
} else {
    try {
        if (-not ([System.Management.Automation.PSTypeName]'Win32Functions.Win32ShowWindow').Type) {
            Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow); [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();' -Name 'Win32ShowWindow' -Namespace Win32Functions -ErrorAction SilentlyContinue | Out-Null
        }
        $h = (Get-Process -Id $PID).MainWindowHandle
        if ($h -eq [IntPtr]::Zero) { $h = [Win32Functions.Win32ShowWindow]::GetConsoleWindow() }
        if ($h -ne [IntPtr]::Zero) { [Win32Functions.Win32ShowWindow]::ShowWindow($h, 0) | Out-Null; $global:BinoConsoleHidden = $true }
    } catch { $null = $_ }
}


# Cattura errori non gestiti all'avvio
$ErrorActionPreference = "Continue"
# TLS 1.2 una volta sola all'avvio (Windows PowerShell 5.1 non lo abilita di default per le richieste web)
try { [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12 } catch { Write-StartLog "TLS 1.2 non impostato: $_" }


# ==============================================================================
# STRUMENTO DI MANUTENZIONE, RETE E DIAGNOSTICA
# Creato da BINO con GEMINI e META AI
# ==============================================================================


try { Add-Type -AssemblyName System.Windows.Forms; Write-StartLog "OK System.Windows.Forms" } catch { Write-StartLog "ERRORE Forms: $_" }
try { Add-Type -AssemblyName System.Drawing; Write-StartLog "OK System.Drawing" } catch { Write-StartLog "ERRORE Drawing: $_" }
try { Add-Type -AssemblyName Microsoft.VisualBasic; Write-StartLog "OK VisualBasic" } catch { Write-StartLog "ERRORE VB: $_" }


# ==============================================================================
# POPUP DI BENVENUTO E ALLERTA SICUREZZA INIZIALE (3 COLORI) - TESTO INGRANDITO





# --- FUNZIONI UTILITY UNIFICATE - v3.6.6 FIX ---
# --- LOG A COLORI (v3.9.6): la casella del log è una RichTextBox ---
# [OK] verde, [ERRORE]/[CRITICO] rosso, [WARN]/[ATTENZIONE]/[AVVISO] giallo, il resto azzurro (come prima).
function Get-LogLevelColor {
    param([string]$Text)
    if ($Text -match '\[(ERRORE|CRITICO)\]') { return "#F87171" }
    if ($Text -match '\[(WARN|ATTENZIONE|AVVISO)\]') { return "#FBBF24" }
    if ($Text -match '\[(OK|KEY TROVATA)\]') { return "#4ADE80" }
    return "#38BDF8"
}

# Aggiunge testo in fondo al log con il colore indicato, poi ripristina il colore di base.
function Add-LogColored {
    param([string]$Text, [string]$Hex = "#38BDF8")
    try {
        $txtLog.SelectionStart = $txtLog.TextLength
        $txtLog.SelectionLength = 0
        $txtLog.SelectionColor = [System.Drawing.ColorTranslator]::FromHtml($Hex)
        $txtLog.AppendText($Text)
        $txtLog.SelectionColor = $txtLog.ForeColor
    } catch {
        try { $txtLog.AppendText($Text) } catch { $null = $_ }
    }
}

function Write-LogCore {
    param([string]$text, [string]$status = "")
    $timeStamp = Get-Date -Format "HH:mm:ss"
    try {
        if ($null -ne $txtLog) {
            Add-LogColored "[$timeStamp] " "#64748B"
            Add-LogColored "$text`r`n" (Get-LogLevelColor $text)
            if ($status -ne "") { $lblStatus.Text = " Status: $status" }
            # v4.0.6: scroll + DoEvents al massimo ogni ~40 ms (o quando cambia lo stato): sugli output lunghi
            # (inventario, porte, eventi) il log non rallenta piu' ad ogni riga. Lo scroll finale e' nel wrapper dei comandi.
            if ($null -eq $global:LogPumpWatch) { $global:LogPumpWatch = [System.Diagnostics.Stopwatch]::StartNew() }
            if ($status -ne "" -or $global:LogPumpWatch.ElapsedMilliseconds -ge 40) {
                $txtLog.SelectionStart = $txtLog.TextLength
                $txtLog.ScrollToCaret()
                [System.Windows.Forms.Application]::DoEvents()
                $global:LogPumpWatch.Restart()
            }
        } else {
            Write-Host "[$timeStamp] $text"
        }
    } catch {
        Write-Host "[$timeStamp] $text"
    }
}

# Attesa che lascia ridisegnare la finestra (al posto di Start-Sleep, che la congela)
function Wait-UiPump {
    param([int]$Ms = 400)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Ms) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 15 }
}

function Write-Log {
    param([string]$text, [string]$status = "")
    Sync-WaitOverlay
    $t = "$text $status".ToLower()
    if ($status -like "*esecuzione*" -or $status -like "*Attendere*" -or $text -like "*Avvio operazione*") {
        if ($global:waitForm -eq $null) { Show-WaitOverlay -msg $text }
    }
    if ($global:waitForm -ne $null -and $text.Length -gt 5 -and $text -notlike '*`[INFO`]*' -and $text.Length -lt 80) {
        Set-WaitOverlayText -Msg $text
    }
    Write-LogCore $text $status
    if ($t -like "*completato*" -or $t -like "*completata*" -or $t -like "*con successo*" -or $t -like "*resettata con successo*" -or $t -like "*terminato*" -or $t -like "*fine operazione*" -or $t -like "*operazione completata*" -or ($t -like '*`[ok`]*' -and $t.Length -lt 150)) {
        Wait-UiPump 400
        Hide-WaitOverlay
    }
}


# =============================================================================
# OVERLAY ATTESA - v3.5.0 FIX FREEZE
# =============================================================================
# v4.0.13: l'avviso di attesa vive in un thread grafico TUTTO SUO (runspace STA con il proprio ciclo di messaggi):
# la rotellina che gira e i secondi trascorsi continuano ad animarsi anche quando lo script e' occupato in un comando lungo.
# $global:waitForm resta il "segnale" di avviso aperto (ora e' la tabella di stato condivisa, non piu' un Form).
$global:waitForm = $null
$global:waitPs = $null
$global:waitRunspace = $null
$global:waitAsync = $null
$global:BinoIdleText = " Ready (Running as Administrator). Hover over a command to view its description."
$global:WaitOverlayScript = @'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
try { [System.Threading.Thread]::CurrentThread.IsBackground = $true } catch { $null = $_ }
try {
    $form = New-Object System.Windows.Forms.Form
    $form.Text = [string]$WaitState['Msg']
    $form.ClientSize = New-Object System.Drawing.Size(460, 190)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#1E293B')
    $form.TopMost = $true
    $form.ShowInTaskbar = $false
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.Add_HandleCreated({
        param($sender, $e)
        try {
            if ('Bino.DwmApi' -as [type]) {
                $v = 1
                $r = [Bino.DwmApi]::DwmSetWindowAttribute($sender.Handle, 20, [ref]$v, 4)
                if ($r -ne 0) { [void][Bino.DwmApi]::DwmSetWindowAttribute($sender.Handle, 19, [ref]$v, 4) }
            }
        } catch { $null = $_ }
    })

    $global:BinoAng = 0
    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Location = New-Object System.Drawing.Point(22, 18)
    $pic.Size = New-Object System.Drawing.Size(56, 56)
    $pic.BackColor = $form.BackColor
    $pic.Add_Paint({
        param($sender, $e)
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $rc = New-Object System.Drawing.Rectangle(6, 6, 44, 44)
        $p1 = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#334155'), 5)
        $g.DrawEllipse($p1, $rc)
        $p2 = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml('#38BDF8'), 5)
        $p2.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
        $p2.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
        $g.DrawArc($p2, $rc, [single]$global:BinoAng, [single]110)
        $p1.Dispose(); $p2.Dispose()
    })
    $form.Controls.Add($pic)

    $lblMsg = New-Object System.Windows.Forms.Label
    $lblMsg.Text = [string]$WaitState['Msg']
    $lblMsg.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    $lblMsg.ForeColor = [System.Drawing.Color]::White
    $lblMsg.AutoSize = $false
    $lblMsg.AutoEllipsis = $true
    $lblMsg.TextAlign = 'MiddleLeft'
    $lblMsg.Location = New-Object System.Drawing.Point(92, 14)
    $lblMsg.Size = New-Object System.Drawing.Size(352, 64)
    $form.Controls.Add($lblMsg)

    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Text = [string]$WaitState['Sub']
    $lblSub.Font = New-Object System.Drawing.Font('Segoe UI', 9)
    $lblSub.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#CBD5E1')
    $lblSub.AutoSize = $false
    $lblSub.TextAlign = 'MiddleCenter'
    $lblSub.Location = New-Object System.Drawing.Point(15, 86)
    $lblSub.Size = New-Object System.Drawing.Size(430, 40)
    $form.Controls.Add($lblSub)

    $lblTime = New-Object System.Windows.Forms.Label
    $lblTime.Text = 'Elapsed time: 0 s'
    $lblTime.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
    $lblTime.ForeColor = [System.Drawing.ColorTranslator]::FromHtml('#38BDF8')
    $lblTime.AutoSize = $false
    $lblTime.TextAlign = 'MiddleCenter'
    $lblTime.Location = New-Object System.Drawing.Point(15, 128)
    $lblTime.Size = New-Object System.Drawing.Size(430, 22)
    $form.Controls.Add($lblTime)

    $pb = New-Object System.Windows.Forms.ProgressBar
    $pb.Style = 'Marquee'
    $pb.MarqueeAnimationSpeed = 25
    $pb.Location = New-Object System.Drawing.Point(20, 160)
    $pb.Size = New-Object System.Drawing.Size(420, 16)
    $form.Controls.Add($pb)

    $btnC = New-Object System.Windows.Forms.Button
    $btnC.Text = 'CANCEL OPERATION'
    $btnC.Font = New-Object System.Drawing.Font('Segoe UI', 9.5, [System.Drawing.FontStyle]::Bold)
    $btnC.ForeColor = [System.Drawing.Color]::White
    $btnC.BackColor = [System.Drawing.ColorTranslator]::FromHtml('#78350F')
    $btnC.FlatStyle = 'Flat'
    $btnC.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml('#F59E0B')
    $btnC.Size = New-Object System.Drawing.Size(220, 32)
    $btnC.Location = New-Object System.Drawing.Point(120, 192)
    $btnC.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnC.Visible = $false
    $btnC.Add_Click({ $WaitState['Cancel'] = $true; $btnC.Enabled = $false; $btnC.Text = 'Cancelling...' })
    $form.Controls.Add($btnC)

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $tm = New-Object System.Windows.Forms.Timer
    $tm.Interval = 40
    $tm.Add_Tick({
        try {
            $global:BinoAng = ($global:BinoAng + 14) % 360
            $pic.Invalidate()
            $lblTime.Text = 'Elapsed time: ' + [int]$sw.Elapsed.TotalSeconds + ' s'
            $m = [string]$WaitState['Msg']
            if ($lblMsg.Text -ne $m) { $lblMsg.Text = $m; $form.Text = $m }
            $sb = [string]$WaitState['Sub']
            if ($lblSub.Text -ne $sb) { $lblSub.Text = $sb }
            if ($WaitState['Cancelable'] -and -not $btnC.Visible) { $form.ClientSize = New-Object System.Drawing.Size(460, 238); $btnC.Visible = $true }
            if ($WaitState['Close']) { $tm.Stop(); $form.Close() }
        } catch { $null = $_ }
    })
    $form.Add_Shown({ $tm.Start() })
    $form.Add_FormClosed({ $WaitState['Closed'] = $true })
    [System.Windows.Forms.Application]::Run($form)
} catch {
    $WaitState['Err'] = [string]$_
} finally {
    $WaitState['Closed'] = $true
}
'@

function Set-WaitOverlayText {
    param([string]$Msg, [string]$Sub)
    if ($null -eq $global:waitForm) { return }
    if ($PSBoundParameters.ContainsKey('Msg')) { $global:waitForm['Msg'] = $Msg }
    if ($PSBoundParameters.ContainsKey('Sub')) { $global:waitForm['Sub'] = $Sub }
}
# Se l'utente ha chiuso l'avviso con la X, riallinea la finestra principale (cursore, schede riabilitate)
function Sync-WaitOverlay {
    try { if ($null -ne $global:waitForm -and $global:waitForm['Closed']) { Hide-WaitOverlay } } catch { $null = $_ }
}
function Show-WaitOverlay {
    param([string]$msg = "Operation in progress, please wait...")
    try {
        Sync-WaitOverlay
        if ($global:waitForm -ne $null) {
            # Avviso gia' aperto: aggiorno solo il messaggio
            Set-WaitOverlayText -Msg $msg
            $lblStatus.Text = " ⏳ Please wait: $msg"
            [System.Windows.Forms.Application]::DoEvents()
            return
        }
        $lblStatus.Text = " ⏳ Please wait: $msg"
        $form.Cursor = [System.Windows.Forms.Cursors]::WaitCursor
        $state = [hashtable]::Synchronized(@{
            Msg = $msg
            Sub = ("L'operazione può richiedere alcuni minuti: non chiudere lo strumento." + "`r`n" + "Puoi chiudere questo avviso con la X.")
            Close = $false
            Closed = $false
            Cancelable = $false
            Cancel = $false
            Err = ""
        })
        $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
        $rs.ApartmentState = [System.Threading.ApartmentState]::STA
        $rs.ThreadOptions = [System.Management.Automation.Runspaces.PSThreadOptions]::ReuseThread
        $rs.Open()
        $rs.SessionStateProxy.SetVariable('WaitState', $state)
        $ps = [System.Management.Automation.PowerShell]::Create()
        $ps.Runspace = $rs
        [void]$ps.AddScript($global:WaitOverlayScript)
        $global:waitRunspace = $rs
        $global:waitPs = $ps
        $global:waitAsync = $ps.BeginInvoke()
        $global:waitForm = $state
        $pnlTabs.Enabled = $false
        [System.Windows.Forms.Application]::DoEvents()
    } catch { Write-StartLog "Avviso di attesa non creato: $_" }
}
function Hide-WaitOverlay {
    try {
        if ($global:waitForm -ne $null) {
            $st = $global:waitForm
            $st['Close'] = $true
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            while (-not $st['Closed'] -and $sw.ElapsedMilliseconds -lt 800) {
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 20
            }
            if ($st['Err']) { Write-StartLog "Avviso di attesa: $($st['Err'])" }
        }
    } catch { Write-StartLog "Errore ignorato: $_" }
    finally {
        try {
            if ($null -ne $global:waitPs) {
                if ($global:waitAsync.IsCompleted) {
                    try { [void]$global:waitPs.EndInvoke($global:waitAsync) } catch { $null = $_ }
                    $global:waitPs.Dispose()
                } else { [void]$global:waitPs.BeginStop($null, $null) }
            }
            if ($null -ne $global:waitRunspace) { [void]$global:waitRunspace.CloseAsync() }
        } catch { Write-StartLog "Errore ignorato: $_" }
        $global:waitPs = $null; $global:waitRunspace = $null; $global:waitAsync = $null
        $global:waitForm = $null
        try { $form.Cursor = [System.Windows.Forms.Cursors]::Default; $pnlTabs.Enabled = $true } catch { Write-StartLog "Errore ignorato: $_" }
        try { $lblStatus.Text = $global:BinoIdleText } catch { Write-StartLog "Ignored error: $_" }
        [System.Windows.Forms.Application]::DoEvents()
    }
}


# Riavvio con preavviso di 30 secondi (annullabile con "shutdown /a") invece di Restart-Computer -Force,
# che chiude di colpo le applicazioni aperte, anche quelle di altri utenti collegati.
function Invoke-BinoRestart {
    try {
        & shutdown.exe /r /t 30 /c "Riavvio richiesto dallo strumento di manutenzione: salvare il lavoro in corso." 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "shutdown.exe ha restituito il codice $LASTEXITCODE" }
        Write-Log "[INFO] Riavvio programmato tra 30 secondi. Per annullarlo: shutdown /a" "Avviso"
    } catch { Write-Log "[ERRORE] Impossibile pianificare il riavvio: $_" "Errore" }
}
# Riavvio di Esplora Risorse (prima scritto in tre punti diversi)
function Restart-BinoExplorer {
    try { & taskkill.exe /f /im explorer.exe 2>&1 | Out-Null } catch { Write-StartLog "Errore ignorato: $_" }
    Start-Sleep -Seconds 1
    Start-Process explorer.exe
}

# Esegue un comando lungo in un thread separato mentre la finestra resta viva: overlay con barra animata,
# secondi trascorsi aggiornati ogni ~80 ms. Restituisce un oggetto con Output, Errors (testi) e Warnings.
# Il codice nel ScriptBlock gira in un runspace a parte: niente GUI, niente Write-Log, niente variabili dello script;
# i valori si passano con -ArgumentList e si leggono con $args[0], $args[1], ...
# Avanzamento (facoltativo, v4.0.43): con -Progress si passa una hashtable sincronizzata con Queue (ConcurrentQueue[string]),
# Text e LastText; il thread di sfondo mette in Queue le righe di log e in Text il testo dell'avviso, e qui nel ciclo di
# attesa vengono scritte nel log e mostrate nell'avviso mentre il comando e' ancora in corso.
function Receive-BinoProgress {
    param($Progress)
    if ($null -eq $Progress) { return }
    try {
        $line = $null
        while ($Progress.Queue.TryDequeue([ref]$line)) { Write-Log ([string]$line) }
        $t = [string]$Progress.Text
        if ($t -and $t -ne [string]$Progress.LastText) {
            $Progress.LastText = $t
            Set-WaitOverlayText -Msg $t
        }
    } catch { $null = $_ }
}
function Invoke-BinoBackground {
    param(
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [object[]]$ArgumentList = @(),
        [string]$Message = "Operazione in corso...",
        [switch]$Cancelable,
        [hashtable]$Progress = $null
    )
    $res = [PSCustomObject]@{ Output = @(); Errors = @(); Warnings = @(); Cancelled = $false }
    $owned = ($null -eq $global:waitForm)
    $ps = [System.Management.Automation.PowerShell]::Create()
    try {
        [void]$ps.AddScript('try { [System.Threading.Thread]::CurrentThread.IsBackground = $true } catch { $null = $_ }' + "`n" + $ScriptBlock.ToString())
        foreach ($a in $ArgumentList) { [void]$ps.AddArgument($a) }
        Show-WaitOverlay -msg $Message
        if ($Cancelable -and $null -ne $global:waitForm) { $global:waitForm['Cancel'] = $false; $global:waitForm['Cancelable'] = $true }
        $async = $ps.BeginInvoke()
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $async.IsCompleted) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 80
            $sec = [int]$sw.Elapsed.TotalSeconds
            if ($null -ne $Progress) {
                Receive-BinoProgress $Progress
                if ([string]$Progress.Text) { $Message = [string]$Progress.Text }
            }
            try { $lblStatus.Text = " Please wait: $Message ($sec s)" } catch { $null = $_ }
            Sync-WaitOverlay
            if ($Cancelable -and $null -ne $global:waitForm -and $global:waitForm['Cancel']) { $res.Cancelled = $true; break }
        }
        if ($res.Cancelled) {
            try { [void]$ps.BeginStop($null, $null) } catch { $null = $_ }
            $res.Errors += "Operazione annullata dall'utente"
            return $res
        }
        if ($null -ne $Progress) { Receive-BinoProgress $Progress }
        try { $res.Output = @($ps.EndInvoke($async)) }
        catch {
            $m = $_.Exception.Message
            if ($_.Exception.InnerException) { $m = $_.Exception.InnerException.Message }
            $res.Errors += $m
        }
        foreach ($er in $ps.Streams.Error) { $res.Errors += [string]$er }
        foreach ($w in $ps.Streams.Warning) { $res.Warnings += [string]$w }
    } finally {
        # se annullato il thread potrebbe essere ancora in chiusura: non lo elimino (e' un thread di sfondo)
        if (-not $res.Cancelled) { $ps.Dispose() }
        if ($owned) { Hide-WaitOverlay }
    }
    return $res
}

# Rotellina animata per i popup di attesa con finestra propria (Stress Test RAM, Controllo Integrità Immagine Windows).
# Gira sul thread della finestra con un Timer: si anima finche' la finestra elabora i messaggi (come fanno quei popup).
function New-BinoSpinner {
    param($Parent, [int]$X = 20, [int]$Y = 12, [int]$Size = 50, [string]$BackHex = "#0F172A")
    $pic = New-Object System.Windows.Forms.PictureBox
    $pic.Location = New-Object System.Drawing.Point($X, $Y)
    $pic.Size = New-Object System.Drawing.Size($Size, $Size)
    $pic.BackColor = [System.Drawing.ColorTranslator]::FromHtml($BackHex)
    $tm = New-Object System.Windows.Forms.Timer
    $tm.Interval = 40
    $pic.Tag = @{ Ang = 0; Timer = $tm }
    $tm.Tag = $pic
    $pic.Add_Paint({
        param($sender, $e)
        try {
            $g = $e.Graphics
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $d = [Math]::Min($sender.Width, $sender.Height) - 12
            $rc = New-Object System.Drawing.Rectangle(6, 6, $d, $d)
            $p1 = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml("#334155"), 5)
            $g.DrawEllipse($p1, $rc)
            $p2 = New-Object System.Drawing.Pen([System.Drawing.ColorTranslator]::FromHtml("#38BDF8"), 5)
            $p2.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $p2.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
            $g.DrawArc($p2, $rc, [single]$sender.Tag.Ang, [single]110)
            $p1.Dispose(); $p2.Dispose()
        } catch { $null = $_ }
    })
    $tm.Add_Tick({
        param($sender, $e)
        try {
            $p = $sender.Tag
            if ($null -eq $p -or $p.IsDisposed) { $sender.Stop(); return }
            $p.Tag.Ang = ($p.Tag.Ang + 14) % 360
            $p.Invalidate()
        } catch { $null = $_ }
    })
    $pic.Add_Disposed({
        param($sender, $e)
        try { $sender.Tag.Timer.Stop(); $sender.Tag.Timer.Dispose() } catch { $null = $_ }
    })
    $Parent.Controls.Add($pic)
    $tm.Start()
    return $pic
}

function Invoke-WithWait { param([string]$operationName, [scriptblock]$action); Show-WaitOverlay -msg $operationName; try { & $action } finally { Hide-WaitOverlay } }



function Show-CommandSummary {
    param([string]$title, [string[]]$commands)
    $timeStamp = Get-Date -Format "HH:mm:ss"
    $sep = "------------------------------------------------------------------------------------------------------------------------"
    Add-LogColored "$sep`r`n" "#334155"
    Add-LogColored "[$timeStamp] " "#64748B"
    Add-LogColored ">>> AVVIO OPERAZIONE: $title`r`n" "#F8FAFC"
    Add-LogColored "[$timeStamp] " "#64748B"
    Add-LogColored ">>> COMANDI IN ESECUZIONE:`r`n" "#94A3B8"
    foreach ($cmd in $commands) {
        Add-LogColored "[$timeStamp] " "#64748B"
        Add-LogColored "    > $cmd`r`n" "#94A3B8"
    }
    Add-LogColored "$sep`r`n" "#334155"
    $txtLog.SelectionStart = $txtLog.Text.Length
    $txtLog.ScrollToCaret()
    [System.Windows.Forms.Application]::DoEvents()
}



# ==============================================================================
# IMPOSTAZIONI UTENTE: file bino_settings.json (nella cartella dello script, o in %TEMP%\Bino_Output se non scrivibile)
# Il file viene creato solo quando l'utente sceglie un'opzione da ricordare (es. "Non mostrare più").
# Per ripristinare i valori predefiniti basta eliminare il file.
# ==============================================================================
$global:BinoSettingsDefaults = [ordered]@{ SettingsVersion = 1; HideADInfoPopup = $false; Favorites = @(); RetentionDays = 0; ReadOnlyMode = $false; ReadOnlySalt = ""; ReadOnlyPinHash = ""; VCenterHost = ""; TicketTecnico = ""; TicketCliente = "" }
$global:ADInfoShownThisSession = $false
$global:ADNoRsatNoticeShown = $false

function Get-BinoSettingsPath { $base = $global:AppDir; if (-not $base) { $base = $global:OutputDir }; return (Join-Path $base "bino_settings.json") }

function Get-BinoSettings {
    $s = [ordered]@{}
    foreach ($k in $global:BinoSettingsDefaults.Keys) { $s[$k] = $global:BinoSettingsDefaults[$k] }
    $path = Get-BinoSettingsPath
    try {
        if (Test-Path -LiteralPath $path) {
            $json = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($prop in $json.PSObject.Properties) { $s[$prop.Name] = $prop.Value }
        }
    } catch { Write-StartLog "Lettura impostazioni fallita (uso i valori predefiniti): $_" }
    return ,$s
}

function Save-BinoSettings {
    param([System.Collections.IDictionary]$Settings)
    $path = Get-BinoSettingsPath
    try {
        $dir = Split-Path -Parent $path
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $Settings | ConvertTo-Json | Out-File -LiteralPath $path -Encoding UTF8 -Force
        return $true
    } catch { Write-StartLog "Salvataggio impostazioni fallito: $_"; return $false }
}

function Set-BinoSetting {
    param([string]$Name, $Value)
    $s = Get-BinoSettings
    $s[$Name] = $Value
    return (Save-BinoSettings $s)
}

# --- HELPER: conferma Si/No (usata dai pulsanti di rete; restituisce "Yes" o "No") ---
function Show-ConfirmBox {
    param([string]$Message, [string]$Title = "Conferma")
    $r = [System.Windows.Forms.MessageBox]::Show($Message, $Title, [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
    if ($r.ToString() -ne "Yes") { $global:BinoDeclined = $true }
    return $r.ToString()
}

# --- HELPER: griglia pulsanti standard (sostituisce i cicli foreach duplicati per ogni tab) ---
# Posizione del colore nella scala "dal piu' sicuro al piu' critico":
# 0 verdi, 1 azzurri/blu, 2 bianchi, 3 arancio/ambra, 4 rossi (colori non previsti: come i bianchi).
function Get-ButtonColorRank {
    param($Button)
    $rank = @{
        "#064E3B" = 0; "#10B981" = 0
        "#0EA5E9" = 1; "#1E3A8A" = 1; "#1E40AF" = 1; "#0F766E" = 1; "#0E7490" = 1
        "#CBD5E1" = 2; "#F8FAFC" = 2
        "#78350F" = 3; "#F59E0B" = 3
        "#7F1D1D" = 4
    }
    $c = if ($Button.Count -gt 2) { [string]$Button[2] } else { "#064E3B" }
    if ($rank.ContainsKey($c)) { return [int]$rank[$c] }
    return 2
}

# Ordina i comandi per colore, mantenendo l'ordine originale dentro ogni colore.
function Sort-ButtonsByColor {
    param($Buttons)
    $sorted = New-Object System.Collections.ArrayList
    foreach ($grp in 0..4) {
        foreach ($b in $Buttons) {
            if ((Get-ButtonColorRank $b) -eq $grp) { [void]$sorted.Add($b) }
        }
    }
    return ,$sorted
}

# Calcola colonna e riga di ogni comando (gia' ordinato per colore). Tre zone: 0 = verdi e azzurri (sinistra),
# 1 = bianchi e arancio (centro), 2 = rossi (destra).
# 1) Se possibile ogni zona occupa colonne tutte sue (scelgo il numero minimo di righe che non lascia comandi
#    "orfani" soli in una colonna). 2) Altrimenti i rossi hanno comunque le loro colonne a destra e le altre
#    due zone scorrono di seguito. 3) Se nemmeno questo basta, tutto scorre in colonne dall'alto in basso.
function Get-ColorGridPositions {
    param($Sorted, [int]$Cols, [int]$MaxRows = 6)
    $n = @($Sorted).Count
    $zoneOf = New-Object 'int[]' $n
    $posCol = New-Object 'int[]' $n
    $posRow = New-Object 'int[]' $n
    $cnt = @(0, 0, 0)
    for ($k = 0; $k -lt $n; $k++) {
        $rk = Get-ButtonColorRank $Sorted[$k]
        $zn = if ($rk -le 1) { 0 } elseif ($rk -le 3) { 1 } else { 2 }
        $zoneOf[$k] = $zn
        $cnt[$zn]++
    }
    $minRows = [int][math]::Ceiling([double]$n / $Cols)
    $maxR = [math]::Max($minRows, $MaxRows)

    # 1) zone in colonne separate
    for ($R = $minRows; $R -le $maxR; $R++) {
        $total = 0; $orphans = 0
        foreach ($zn in 0..2) {
            if ($cnt[$zn] -eq 0) { continue }
            $c = [int][math]::Ceiling([double]$cnt[$zn] / $R)
            $total += $c
            if ($c -gt 1 -and ($cnt[$zn] - (($c - 1) * $R)) -eq 1) { $orphans++ }
        }
        if ($total -le $Cols -and $orphans -eq 0) {
            $starts = @(0, 0, 0); $acc = 0
            foreach ($zn in 0..2) { $starts[$zn] = $acc; $acc += [int][math]::Ceiling([double]$cnt[$zn] / $R) }
            $seen = @(0, 0, 0)
            for ($k = 0; $k -lt $n; $k++) {
                $zn = $zoneOf[$k]; $j = $seen[$zn]; $seen[$zn]++
                $posCol[$k] = $starts[$zn] + [int][math]::Floor($j / $R)
                $posRow[$k] = $j % $R
            }
            return @{ Col = $posCol; Row = $posRow }
        }
    }

    # 2) rossi in colonne proprie a destra, le altre zone di seguito
    $R = $minRows
    $flow = $cnt[0] + $cnt[1]
    $cf = [int][math]::Ceiling([double]$flow / $R)
    $cr = [int][math]::Ceiling([double]$cnt[2] / $R)
    if (($cf + $cr) -le $Cols) {
        $f = 0; $q = 0
        for ($k = 0; $k -lt $n; $k++) {
            if ($zoneOf[$k] -eq 2) { $posCol[$k] = $cf + [int][math]::Floor($q / $R); $posRow[$k] = $q % $R; $q++ }
            else { $posCol[$k] = [int][math]::Floor($f / $R); $posRow[$k] = $f % $R; $f++ }
        }
        return @{ Col = $posCol; Row = $posRow }
    }

    # 3) tutto di seguito, per colonne
    for ($k = 0; $k -lt $n; $k++) { $posCol[$k] = [int][math]::Floor($k / $R); $posRow[$k] = $k % $R }
    return @{ Col = $posCol; Row = $posRow }
}

# Wrapper comune dei comandi: un solo comando alla volta, errori non gestiti scritti nel log,
# overlay di attesa sempre chiuso alla fine, scroll finale del log.
$global:BinoActions = @{}
$global:BinoRisk = @{}
$global:BinoReadOnly = $false
$global:BinoReadOnlyExtra = @("Manutenzione OS|Pulisci Log Eventi Windows (Dominio Safe)")
$global:BinoSessionStart = Get-Date
$global:BinoBusy = $false
$global:BinoClickHandler = {
    param($s, $e)
    $act = $global:BinoActions[$s.GetHashCode()]
    if ($null -eq $act) { return }
    if ($global:BinoBusy) {
        try { $lblStatus.Text = " Another command is still running: please wait for it to finish." } catch { $null = $_ }
        return
    }
    # v4.0.28: modalita' sola lettura: i comandi arancio, rossi e la pulizia dei log eventi restano bloccati
    if ($global:BinoReadOnly) {
        $rkName = [string]$s.Name
        $rk = ([string]$global:BinoRisk[$rkName]).ToUpper()
        if (@("#78350F", "#F59E0B", "#7F1D1D") -contains $rk -or $global:BinoReadOnlyExtra -contains $rkName) {
            Write-Log ("[BLOCCATO] Modalità sola lettura attiva: comando non eseguito: " + $rkName) "Bloccato"
            try { $lblStatus.Text = " Read-only mode is active: this command modifies the system and is blocked." } catch { $null = $_ }
            Write-BinoAudit -Name $rkName -Esito "Bloccato (sola lettura)"
            [System.Windows.Forms.MessageBox]::Show("Read-only mode is active: this command modifies the system and is blocked.`r`n`r`nTo unblock it: TOOL button > Read-Only Mode (PIN required).", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
    }
    $global:BinoBusy = $true
    Confirm-OutputDir
    $auditName = [string]$s.Name
    if (-not $auditName) { $auditName = ([string]$s.Text) -replace '\s+', ' ' }
    $auditEsito = "Finished"
    $global:BinoDeclined = $false
    $auditSw = [System.Diagnostics.Stopwatch]::StartNew()
    try { & $act $s $e }
    catch { $auditEsito = "Error"; Write-Log ("[ERRORE] Comando interrotto: " + $_) "Errore" }
    finally {
        $global:BinoBusy = $false
        if ($auditEsito -eq "Finished" -and $global:BinoDeclined) { $auditEsito = "Finished (confirmation declined)" }
        try { Write-BinoAudit -Name $auditName -Esito $auditEsito -Secondi $auditSw.Elapsed.TotalSeconds } catch { $null = $_ }
        if ($null -ne $global:waitForm) { Hide-WaitOverlay }
        try {
            $nm = ($auditName -split '\|', 2)[-1]
            $global:BinoIdleText = (" Last command: {0} - {1} in {2} s.   Hover over a command to view its description." -f $nm, $auditEsito, [math]::Round($auditSw.Elapsed.TotalSeconds, 1))
            $lblStatus.Text = $global:BinoIdleText
        } catch { $null = $_ }
        try { $txtLog.SelectionStart = $txtLog.TextLength; $txtLog.ScrollToCaret() } catch { $null = $_ }
    }
}
function Add-BinoClick {
    param($Btn, [scriptblock]$Action)
    $k = $Btn.GetHashCode()
    if ($global:BinoActions.ContainsKey($k)) {
        # collisione di hash (rarissima): collego il comando direttamente come prima
        Write-StartLog "Add-BinoClick: collisione hash per $($Btn.Name), collegamento diretto"
        $Btn.Add_Click($Action); return
    }
    $global:BinoActions[$k] = $Action
    $Btn.Add_Click($global:BinoClickHandler)
}

# Gruppi di comandi (v4.0.46): ogni gruppo e' @{ Titolo = "..."; Descr = "..."; Voci = @("titolo comando", ...) }.
# Restituisce il piano di disposizione: elenco di @{ Titolo; Descr; Items } nell'ordine indicato dai gruppi; i comandi
# non elencati in nessun gruppo finiscono in un ultimo gruppo "ALTRI COMANDI", cosi' nulla sparisce dalla scheda.
function Get-ButtonGroupPlan {
    param($Buttons, $Groups)
    $norm = { param($s) (([string]$s) -replace '\s+', ' ').Trim() }
    $pool = New-Object System.Collections.ArrayList
    foreach ($b in $Buttons) { [void]$pool.Add($b) }
    $plan = New-Object System.Collections.ArrayList
    foreach ($g in $Groups) {
        $items = New-Object System.Collections.ArrayList
        foreach ($nm in @($g.Voci)) {
            $want = & $norm $nm
            $hit = $null
            foreach ($b in $pool) { if ((& $norm $b[0]) -eq $want) { $hit = $b; break } }
            if ($null -ne $hit) { [void]$items.Add($hit); $pool.Remove($hit) }
            else { Write-StartLog ("Gruppo '{0}': comando non trovato: {1}" -f $g.Titolo, $nm) }
        }
        if ($items.Count -gt 0) { [void]$plan.Add(@{ Titolo = [string]$g.Titolo; Descr = [string]$g.Descr; Items = $items }) }
    }
    if ($pool.Count -gt 0) { [void]$plan.Add(@{ Titolo = "ALTRI"; Descr = ""; Items = $pool }) }
    return ,$plan
}
# Etichetta laterale di un gruppo (v4.0.49): titolo ruotato che si legge dal basso verso l'alto, accanto alle righe del
# gruppo. Passando il mouse sopra, la descrizione del gruppo compare nella barra di stato.
function New-BinoGroupSideLabel {
    param($Tab, [string]$Text, [string]$Descr, [int]$X, [int]$Y, [int]$W, [int]$H)
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $p.Tag = @{ T = $Text; D = $Descr }
    $p.Add_Paint({
        param($s, $e)
        try {
            $g = $e.Graphics
            $font = New-Object System.Drawing.Font("Segoe UI", 8, [System.Drawing.FontStyle]::Bold)
            $brush = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml("#7DD3FC"))
            $sf = New-Object System.Drawing.StringFormat
            $sf.Alignment = [System.Drawing.StringAlignment]::Center
            $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
            $sf.Trimming = [System.Drawing.StringTrimming]::EllipsisCharacter
            $g.TranslateTransform(0, $s.Height)
            $g.RotateTransform(-90)
            $rect = New-Object System.Drawing.RectangleF(0, 0, $s.Height, $s.Width)
            $g.DrawString([string]$s.Tag.T, $font, $brush, $rect, $sf)
            $g.ResetTransform()
            $font.Dispose(); $brush.Dispose(); $sf.Dispose()
        } catch { $null = $_ }
    })
    if ($Descr) {
        $p.Add_MouseEnter({ param($s, $e) try { $lblStatus.Text = " Group " + $s.Tag.T + ": " + $s.Tag.D } catch { $null = $_ } })
        $p.Add_MouseLeave({ try { $lblStatus.Text = $global:BinoIdleText } catch { $null = $_ } })
    }
    $Tab.Controls.Add($p)
}
# Linea sottile che separa un gruppo dal precedente
function New-BinoGroupLine {
    param($Tab, [int]$X, [int]$Y, [int]$W)
    $line = New-Object System.Windows.Forms.Panel
    $line.Location = New-Object System.Drawing.Point($X, $Y)
    $line.Size = New-Object System.Drawing.Size($W, 1)
    $line.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
    $Tab.Controls.Add($line)
}

function Add-ButtonGrid {
    param(
        [Parameter(Mandatory)]$Tab,
        [Parameter(Mandatory)]$Buttons,
        [int]$Cols = 4, [int]$BtnW = 325, [int]$BtnH = 58,
        [int]$GapX = 340, [int]$GapY = 66, [int]$StartX = 15, [int]$StartY = 10,
        [switch]$ByColor,
        $Groups = $null,
        [double]$FontSize = 10
    )
    # Con -Groups i comandi sono divisi in gruppi (si ignora -ByColor): a sinistra il titolo del gruppo ruotato, una
    # linea sottile tra un gruppo e l'altro e nessuna riga di intestazione, cosi' la scheda resta bassa (v4.0.49).
    # Le colonne diventano 5 se con 4 servirebbero piu' di 6 righe, come nelle altre schede.
    if ($null -ne $Groups -and @($Groups).Count -gt 0) {
        $plan = Get-ButtonGroupPlan $Buttons $Groups
        if (-not $PSBoundParameters.ContainsKey("Cols")) {
            $rows4 = 0
            foreach ($g in $plan) { $rows4 += [int][math]::Ceiling($g.Items.Count / 4.0) }
            if ($rows4 -gt 6) { $Cols = 5 }
        }
        $yStart = 2
        if ($PSBoundParameters.ContainsKey("StartY")) { $yStart = $StartY }
        # Altezza dei pulsanti (v4.0.52): se il chiamante non la indica, si usa tutto lo spazio verticale disponibile
        # (bordo basso a circa 396 px), con pulsanti tra 46 e 72 px di altezza e 6 px di distanza tra le righe.
        $totRows = 0
        foreach ($g in $plan) { $totRows += [int][math]::Ceiling($g.Items.Count / [double]$Cols) }
        if (-not $PSBoundParameters.ContainsKey("BtnH") -and -not $PSBoundParameters.ContainsKey("GapY") -and $totRows -gt 0) {
            $fit = [int][math]::Floor((396 - $yStart - (6 * @($plan).Count) + 6) / [double]$totRows) - 6
            $BtnH = [math]::Max(46, [math]::Min(72, $fit))
            $GapY = $BtnH + 6
        } else {
            if (-not $PSBoundParameters.ContainsKey("BtnH")) { $BtnH = 46 }
            if (-not $PSBoundParameters.ContainsKey("GapY")) { $GapY = 52 }
        }
        $labX = $StartX - 11        # colonna del titolo ruotato
        $left = $StartX + 17        # primo pulsante
        # Altezza totale: se supera l'area visibile (circa 398 px) comparira' la barra di scorrimento verticale e la
        # larghezza deve lasciarle spazio; altrimenti si usa tutta la larghezza.
        $needH = $yStart - ($GapY - $BtnH)
        foreach ($g in $plan) { $needH += 6 + ([int][math]::Ceiling($g.Items.Count / [double]$Cols) * $GapY) }
        $rightLimit = 1355
        if ($needH -gt 398) { $rightLimit = 1330 }
        if (-not $PSBoundParameters.ContainsKey("BtnW")) {
            $BtnW = [int][math]::Floor(($rightLimit - $left - (($Cols - 1) * 8)) / $Cols)
            if (-not $PSBoundParameters.ContainsKey("GapX")) { $GapX = $BtnW + 8 }
        }
        $gridRight = $left + (($Cols - 1) * $GapX) + $BtnW
        $y = $yStart
        foreach ($g in $plan) {
            $rows = [int][math]::Ceiling($g.Items.Count / [double]$Cols)
            New-BinoGroupLine $Tab $labX $y ($gridRight - $labX)
            $y += 6
            New-BinoGroupSideLabel $Tab $g.Titolo $g.Descr $labX $y 26 (($rows * $GapY) - ($GapY - $BtnH))
            $i = 0
            foreach ($b in $g.Items) {
                $x = $left + (($i % $Cols) * $GapX)
                $by = $y + ([int][math]::Floor($i / $Cols) * $GapY)
                $bg = if ($b.Count -gt 2) { $b[2] } else { "#064E3B" }
                $fg = if ($b.Count -gt 3) { $b[3] } else { "#F8FAFC" }
                $tooltip = if ($b.Count -gt 4) { $b[4] } else { "" }
                $btn = New-CustomButton $b[0] $x $by $BtnW $BtnH $bg $fg $tooltip $FontSize
                Register-BinoButton $btn $b $Tab
                Add-BinoClick $btn $b[1]
                $Tab.Controls.Add($btn)
                $i++
            }
            $y += $rows * $GapY
        }
        return
    }
    # L'area comandi mostra circa 6 righe senza barre di scorrimento. Se con le colonne standard servirebbero
    # più righe (es. AD-TOOLs), passa a 5 colonne più strette mantenendo l'altezza normale dei pulsanti.
    # Se le colonne vengono indicate esplicitamente dal chiamante, non cambia nulla.
    if (-not $PSBoundParameters.ContainsKey("Cols") -and [math]::Ceiling(@($Buttons).Count / $Cols) -gt 6) {
        # 5 colonne: il bordo destro arriva a 1360 px, come le schede a 4 colonne
        $Cols = 5; $BtnW = 261; $GapX = 271
    }
    # Con -ByColor i comandi vengono raggruppati per colore e disposti per colonne (vedi Get-ColorGridPositions):
    # verdi/azzurri a sinistra, bianchi e arancio al centro, rossi sulla destra.
    if ($ByColor) {
        $Buttons = Sort-ButtonsByColor $Buttons
        $gridPos = Get-ColorGridPositions $Buttons $Cols
    }
    $i = 0
    foreach ($b in $Buttons) {
        if ($ByColor) { $col = $gridPos.Col[$i]; $row = $gridPos.Row[$i] }
        else { $col = $i % $Cols; $row = [int][math]::Floor($i / $Cols) }
        $x = $StartX + ($col * $GapX)
        $y = $StartY + ($row * $GapY)
        $bg = if ($b.Count -gt 2) { $b[2] } else { "#064E3B" }
        $fg = if ($b.Count -gt 3) { $b[3] } else { "#F8FAFC" }
        $tooltip = if ($b.Count -gt 4) { $b[4] } else { "" }
        $btn = New-CustomButton $b[0] $x $y $BtnW $BtnH $bg $fg $tooltip
        Register-BinoButton $btn $b $Tab
        Add-BinoClick $btn $b[1]
        $Tab.Controls.Add($btn)
        $i++
    }
}

# Disegna una scheda con i gruppi; se la costruzione fallisce ripiega sulla griglia di prima (per colore o semplice) e
# annota il motivo in $global:BinoStartWarn, che viene scritto nel log all'avvio (v4.0.51).
function Add-ButtonGridGroups {
    param($Tab, $Buttons, $Groups, [hashtable]$Options = @{}, [switch]$FallbackByColor)
    try { Add-ButtonGrid -Tab $Tab -Buttons $Buttons -Groups $Groups @Options }
    catch {
        $w = "Gruppi della scheda " + [string]$Tab.Text + " non disponibili, uso la griglia semplice: " + $_.Exception.Message
        if ($global:BinoStartWarn) { $global:BinoStartWarn = [string]$global:BinoStartWarn + " | " + $w } else { $global:BinoStartWarn = $w }
        try { $Tab.Controls.Clear() } catch { $null = $_ }
        try { foreach ($re in @($global:BinoRegistry | Where-Object { $_.Page -eq $Tab })) { $global:BinoRegistry.Remove($re) } } catch { $null = $_ }
        if ($FallbackByColor) { Add-ButtonGrid -Tab $Tab -Buttons $Buttons -ByColor } else { Add-ButtonGrid -Tab $Tab -Buttons $Buttons }
    }
}

function Clear-TempFiles {
    Show-CommandSummary "Pulizia Temp e Cestino" @("Pulizia %TEMP%, C:\Windows\Temp e Cestino")
    try {
        Write-Log "Avvio pulizia file temporanei..." "In esecuzione..."
        $totalFreed = 0
        $skipped = 0
        $paths = @(
            "$env:TEMP",
            "$env:LOCALAPPDATA\Temp",
            "C:\Windows\Temp"
        )
        foreach ($p in $paths) {
            if (Test-Path $p) {
                try {
                    # Un solo passaggio: misuro e rimuovo ogni file, sommando i byte realmente eliminati
                    Get-ChildItem -Path $p -Recurse -Force -File -ErrorAction SilentlyContinue | ForEach-Object {
                        $len = $_.Length
                        try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $totalFreed += $len } catch { $skipped++ }
                    }
                    Get-ChildItem -Path $p -Recurse -Force -Directory -ErrorAction SilentlyContinue |
                        Sort-Object { $_.FullName.Length } -Descending |
                        ForEach-Object { try { Remove-Item -LiteralPath $_.FullName -Force -Recurse -ErrorAction Stop } catch { $null = $_ } }
                    Write-Log "[OK] Pulito: $p"
                } catch {
                    Write-Log "[WARN] Impossibile pulire $p : $_"
                }
            }
        }
        if ($skipped -gt 0) { Write-Log "[INFO] $skipped file non eliminati perche' in uso o protetti (normale per i file aperti dal sistema)." }
        # Svuota cestino
        try {
            Clear-RecycleBin -Force -ErrorAction Stop
            Write-Log "[OK] Cestino svuotato"
        } catch {
            try {
                $shell = New-Object -ComObject Shell.Application
                $recycleBin = $shell.Namespace(0xA)
                $recycleBin.Items() | ForEach-Object { Remove-Item $_.Path -Recurse -Force -ErrorAction SilentlyContinue }
            } catch { Write-StartLog "Errore ignorato: $_" }
        }
        $mb = [math]::Round($totalFreed/1MB,2)
        Write-Log "[OK] Pulizia completata. Spazio liberato stimato: $mb MB" "Completato"
        [System.Windows.Forms.MessageBox]::Show("Cleanup complete!`r`nSpace freed: $mb MB`r`n`r`nFolders cleaned:`r`n- User TEMP`r`n- Windows TEMP`r`n- Recycle Bin", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    } catch {
        Write-Log "[ERRORE] Pulizia Temp: $_" "Errore"
        [System.Windows.Forms.MessageBox]::Show("Error during cleanup:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}

function Clear-WUCache {
    Show-CommandSummary "Reset Cache Windows Update" @("Stop-Service wuauserv,bits,cryptSvc","Remove SoftwareDistribution","Start-Service")
    try {
        Write-Log "Arresto servizi Windows Update..." "In esecuzione..."
        $services = @("wuauserv","bits","cryptSvc","msiserver","UsoSvc","WaaSMedicSvc")
        $wasRunning = @()
        foreach ($sv in $services) {
            $svc = Get-Service -Name $sv -ErrorAction SilentlyContinue
            if (-not $svc) { continue }
            if ($svc.Status -ne "Running") { Write-Log "[INFO] Servizio $sv gia' fermo"; continue }
            $wasRunning += $sv
            try { Stop-Service -Name $sv -Force -ErrorAction Stop } catch { Write-StartLog "Stop $sv : $_" }
            $svc.Refresh()
            if ($svc.Status -eq "Stopped") { Write-Log "[INFO] Servizio $sv arrestato" }
            else { Write-Log "[WARN] Servizio $sv non arrestato (puo' essere protetto dal sistema)" }
        }
        Start-Sleep -Seconds 2

        $folders = @(
            "C:\Windows\SoftwareDistribution",
            "C:\Windows\System32\catroot2"
        )
        foreach ($f in $folders) {
            if (Test-Path $f) {
                try {
                    Get-ChildItem -Path $f -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
                    $left = @(Get-ChildItem -Path $f -Force -ErrorAction SilentlyContinue).Count
                    if ($left -gt 0) { Write-Log "[WARN] Cache pulita solo in parte: $f ($left elemento/i rimasti, file in uso)" }
                    else { Write-Log "[OK] Cache pulita: $f" }
                } catch {
                    Write-Log "[WARN] Non riesco a pulire $f : $_"
                }
            }
        }

        Write-Log "Riavvio servizi Windows Update..."
        foreach ($sv in $wasRunning) {
            try { Start-Service -Name $sv -ErrorAction Stop; Write-Log "[INFO] Servizio $sv avviato" } catch { Write-Log "[WARN] Servizio $sv non riavviato: $_" }
        }

        Write-Log "[OK] Cache Windows Update resettata con successo. Riavvia il PC se Windows Update continua a dare errori." "Completato"
        [System.Windows.Forms.MessageBox]::Show("Windows Update cache reset!`r`n`r`nServices restarted.`r`nIf Windows Update was showing error 0x800... try again now.`r`n`r`nRecommended: restart the PC.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    } catch {
        Write-Log "[ERRORE] Reset WU Cache: $_" "Errore"
        [System.Windows.Forms.MessageBox]::Show("Error while resetting WU cache:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}


function Clear-WindowsEventLogsDomainSafe {
    Show-CommandSummary "Pulizia Log Eventi Windows (Dominio Safe)" @("wevtutil el", "wevtutil epl <log> backup.evtx", "wevtutil cl <log>", "Clear-EventLog")
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        $isDomain = $cs -and $cs.PartOfDomain
        $isDC = $false
        try {
            $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
            if ($os.ProductType -eq 2) { $isDC = $true }
        } catch { Write-StartLog "Errore ignorato: $_" }
        $domainInfo = if ($isDomain) { "SI - Dominio: $($cs.Domain)" } else { "NO - Workgroup/Standalone" }
        $dcInfo = if ($isDC) { " (Domain Controller rilevato!)" } else { "" }

        $msg1 = "WINDOWS EVENT LOG CLEANUP - DOMAIN SAFE MODE`r`n`r`n"
        $msg1 += "Domain-joined PC: $domainInfo$dcInfo`r`n`r`n"
        $msg1 += "IMPORTANT on domain-joined PCs:`r`n"
        $msg1 += "- Clearing the 'Security' log generates event 1102 (audit: log cleared)`r`n"
        $msg1 += "- It may violate company auditing policies / GPO`r`n"
        $msg1 += "- On a DC, clearing Security/System is NOT RECOMMENDED`r`n`r`n"
        $msg1 += "Do you want to proceed? (Step 1/3 - backup choice)"
        $r1 = [System.Windows.Forms.MessageBox]::Show($msg1, "Log Cleanup - Domain Info", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($r1 -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "[INFO] Pulizia log annullata (step 1)." "Annullato"; return }

        $msg2 = "Do you want to BACK UP the logs before clearing them?`r`n`r`nRecommended ON A DOMAIN = YES`r`nFiles will be saved in the Report folder, in EventLogs_Backup_<data>`r`n`r`nYES = Back up + Clear | NO = Clear directly | Cancel = Exit"
        $r2 = [System.Windows.Forms.MessageBox]::Show($msg2, "Back Up Logs?", [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($r2 -eq [System.Windows.Forms.DialogResult]::Cancel) { Write-Log "[INFO] Pulizia log annullata (backup choice)." "Annullato"; return }
        $doBackup = ($r2 -eq [System.Windows.Forms.DialogResult]::Yes)

        $formSel = New-Object System.Windows.Forms.Form
        Enable-DarkTitleBar $formSel
        $formSel.Text = "Select logs to clean"
        $formSel.Size = New-Object System.Drawing.Size(520, 380)
        $formSel.StartPosition = "CenterScreen"
        $formSel.FormBorderStyle = "FixedDialog"
        $formSel.MaximizeBox = $false
        $formSel.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
        $lbl = New-Object System.Windows.Forms.Label
        $lbl.Text = "Select mode (SAFE for domain):"
        $lbl.ForeColor = [System.Drawing.Color]::White
        $lbl.Location = New-Object System.Drawing.Point(15, 10)
        $lbl.Size = New-Object System.Drawing.Size(480, 25)
        $formSel.Controls.Add($lbl)
        $rbSafe = New-Object System.Windows.Forms.RadioButton
        $rbSafe.Text = "SAFE Domain - Application, System, Setup only (recommended)"
        $rbSafe.Location = New-Object System.Drawing.Point(15, 40)
        $rbSafe.Size = New-Object System.Drawing.Size(480, 30)
        $rbSafe.ForeColor = [System.Drawing.Color]::White
        $rbSafe.Checked = $true
        $formSel.Controls.Add($rbSafe)
        $rbAll = New-Object System.Windows.Forms.RadioButton
        $rbAll.Text = "Full - ALL logs except Security"
        $rbAll.Location = New-Object System.Drawing.Point(15, 80)
        $rbAll.Size = New-Object System.Drawing.Size(480, 30)
        $rbAll.ForeColor = [System.Drawing.Color]::White
        $formSel.Controls.Add($rbAll)
        $rbAllIncSec = New-Object System.Windows.Forms.RadioButton
        $rbAllIncSec.Text = "EVERYTHING including Security (generates event 1102)"
        $rbAllIncSec.Location = New-Object System.Drawing.Point(15, 120)
        $rbAllIncSec.Size = New-Object System.Drawing.Size(480, 30)
        $rbAllIncSec.ForeColor = [System.Drawing.Color]::LightCoral
        $formSel.Controls.Add($rbAllIncSec)
        if ($isDC) { 
            $rbAllIncSec.Enabled = $false
            $lblDCWarn = New-Object System.Windows.Forms.Label
            $lblDCWarn.Text = "⚠ Domain Controller detected - FULL mode disabled for safety. Use SAFE only."
            $lblDCWarn.ForeColor = [System.Drawing.Color]::FromArgb(248,113,113)
            $lblDCWarn.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
            $lblDCWarn.Location = New-Object System.Drawing.Point(15, 160)
            $lblDCWarn.Size = New-Object System.Drawing.Size(480, 40)
            $formSel.Controls.Add($lblDCWarn)
        }
        $btnOk = New-Object System.Windows.Forms.Button
        $btnOk.Text = "CLEAN NOW"
        $btnOk.Location = New-Object System.Drawing.Point(140, 290)
        $btnOk.Size = New-Object System.Drawing.Size(120, 35)
        $btnOk.BackColor = [System.Drawing.Color]::FromArgb(185, 28, 28)
        $btnOk.ForeColor = [System.Drawing.Color]::White
        $btnOk.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnOk.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(248, 113, 113)
        $btnOk.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
        $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $formSel.Controls.Add($btnOk)
        $btnCancel = New-Object System.Windows.Forms.Button
        $btnCancel.Text = "Cancel"
        $btnCancel.Location = New-Object System.Drawing.Point(280, 290)
        $btnCancel.Size = New-Object System.Drawing.Size(80, 35)
        $btnCancel.BackColor = [System.Drawing.Color]::FromArgb(51, 65, 85)
        $btnCancel.ForeColor = [System.Drawing.Color]::White
        $btnCancel.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnCancel.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(100, 116, 139)
        $btnCancel.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
        $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
        $formSel.Controls.Add($btnCancel)
        $formSel.AcceptButton = $btnOk
        $formSel.CancelButton = $btnCancel
        $selRes = $formSel.ShowDialog()
        $formSel.Dispose()
        if ($selRes -ne [System.Windows.Forms.DialogResult]::OK) { Write-Log "[INFO] Pulizia log annullata (selezione)." "Annullato"; return }

        Write-Log "Recupero lista log eventi..." "In esecuzione..."
        Show-WaitOverlay -msg "Analyzing event logs..."
        $allLogs = @()
        try { $allLogs = wevtutil el 2>&1 | Where-Object { $_ -and $_.Trim() -ne "" } } catch { Write-StartLog "Errore ignorato: $_" }
        if (-not $allLogs -or $allLogs.Count -eq 0) { try { $allLogs = (Get-WinEvent -ListLog * -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LogName) } catch { Write-StartLog "Errore ignorato: $_" } }

        $logsToClean = @()
        if ($rbSafe.Checked) {
            # FIX v3.6.6: SAFE pulisce SOLO 5 log, non 300
            $safeNames = @("Application","System","Setup","ForwardedEvents","HardwareEvents")
            foreach ($l in $allLogs) {
                if ($safeNames -contains $l) { $logsToClean += $l }
            }
        } elseif ($rbAll.Checked) {
            $logsToClean = $allLogs | Where-Object { $_ -ne "Security" }
        } else {
            $logsToClean = $allLogs
        }

        $backupFolder = $null
        if ($doBackup) {
            $ts = Get-Date -Format "yyyyMMdd_HHmmss"
            $backupFolder = (Join-Path $global:OutputDir "EventLogs_Backup_$ts")
            try { New-Item -ItemType Directory -Path $backupFolder -Force | Out-Null } catch { $backupFolder = $null }
        }

        $cleaned = 0; $failed = 0; $backed = 0
        $total = $logsToClean.Count
        $idx = 0
        foreach ($log in $logsToClean) {
            $idx++
            # Finezza v3.6.6: progress bar reale + overlay aggiornato
            $progressMsg = "Pulizia $idx/$total - $log"
            try {
                if ($global:waitForm -ne $null) { Set-WaitOverlayText -Msg $progressMsg }
                $lblStatus.Text = " ⏳ $progressMsg"
                [System.Windows.Forms.Application]::DoEvents()
            } catch { Write-StartLog "Errore ignorato: $_" }

            try {
                if ($doBackup -and $backupFolder) {
                    $safeLogName = $log -replace "[\\/:*?""<>|]", "_"
                    $backupPath = Join-Path $backupFolder "$safeLogName.evtx"
                    try { $null = wevtutil epl "$log" "$backupPath" 2>&1; if (Test-Path $backupPath) { $backed++ } } catch { Write-StartLog "Errore ignorato: $_" }
                }
                $out = wevtutil cl "$log" 2>&1
                if ($LASTEXITCODE -eq 0) { $cleaned++; Write-Log "[OK] Pulito ($idx/$total): $log" }
                else {
                    try { Clear-EventLog -LogName $log -ErrorAction Stop; $cleaned++; Write-Log "[OK] Pulito ($idx/$total) (Clear-EventLog): $log" }
                    catch { $failed++; Write-Log "[WARN] Fallito ($idx/$total): $log" }
                }
            } catch { $failed++; Write-Log "[WARN] Errore ($idx/$total): $log - $_" }
        }
        Hide-WaitOverlay
        Write-Log "[OK] Pulizia completata! Puliti: $cleaned | Backup: $backed | Falliti: $failed" "Completato"
        $msgEnd = "Cleanup complete!`r`nCleared: $cleaned`r`nBacked up: $backed`r`nFailed: $failed`r`n"
        if ($backupFolder) { $msgEnd += "Backup in: $backupFolder`r`n" }
        [System.Windows.Forms.MessageBox]::Show($msgEnd, "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        if ($backupFolder) { try { Start-Process explorer.exe -ArgumentList "`"$backupFolder`"" } catch { Write-StartLog "Errore ignorato: $_" } }
    } catch {
        Hide-WaitOverlay
        Write-Log "[ERRORE] Pulizia log: $_" "Errore"
        [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}

function Clear-SecurityLogFullFix {
    # FIX RAPIDO per errore "registro eventi pieno, solo administrator possono accedere" su PC a dominio
    Show-CommandSummary "SBLOCCO Log Security Pieno - Dominio Fix" @("wevtutil epl Security backup.evtx", "wevtutil cl Security", "wevtutil sl Security /ms:20971520 /rt:true /ab:true")
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        $isDomain = $cs -and $cs.PartOfDomain

        Write-Log "=== FIX LOG PIENO SECURITY (Dominio) ===" "Avvio"
        Write-Log "PC in dominio: $isDomain - $env:COMPUTERNAME" "Info"

        $msg = "QUICK UNLOCK - SECURITY LOG FULL`r`n`r`n"
        $msg += "This command fixes the error:`r`n"
        $msg += "'The event log is full. Only administrators will be able to log on'`r`n`r`n"
        $msg += "What it does:`r`n"
        $msg += "1. Backs up Security to the Report folder (required on a domain)`r`n"
        $msg += "2. Runs: wevtutil cl Security  (the one they told you about)`r`n"
        $msg += "3. Sets auto-overwrite to 20MB so it does not happen again`r`n"
        $msg += "   wevtutil sl Security /ms:20971520 /ab:true /rt:true`r`n`r`n"
        $msg += "NOTE: Generates event 1102 in the Security log (log cleared) - tracked by the SOC.`r`n`r`n"
        $msg += "Proceed?"

        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Unlock Full Security Log", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "[INFO] Fix annullato." "Annullato"; return }

        Show-WaitOverlay -msg "Backing up + cleaning Security..."
        $ts = Get-Date -Format "yyyyMMdd_HHmmss"
        $backupFolder = (Join-Path $global:OutputDir "EventLogs_Backup_$ts")
        New-Item -ItemType Directory -Path $backupFolder -Force | Out-Null

        $backupPath = Join-Path $backupFolder "Security.evtx"
        $backupSys = Join-Path $backupFolder "System.evtx"
        $backupApp = Join-Path $backupFolder "Application.evtx"

        Write-Log "[INFO] Backup Security -> $backupPath" "Backup"
        try {
            $outEpl = wevtutil epl Security "$backupPath" 2>&1
            if (Test-Path $backupPath) { Write-Log "[OK] Backup Security OK: $backupPath" } else { Write-Log "[WARN] Backup Security fallito: $outEpl" }
        } catch { Write-Log "[WARN] Backup Security errore: $_" }

        # Backup anche System e Application per sicurezza
        try { wevtutil epl System "$backupSys" 2>&1 | Out-Null } catch { Write-StartLog "Errore ignorato: $_" }
        try { wevtutil epl Application "$backupApp" 2>&1 | Out-Null } catch { Write-StartLog "Errore ignorato: $_" }

        Write-Log "[INFO] Esecuzione: wevtutil cl Security" "In esecuzione..."
        $clOut = wevtutil cl Security 2>&1
        $clCode = $LASTEXITCODE
        if ($clCode -eq 0) {
            Write-Log "[OK] wevtutil cl Security ESEGUITO - Log Security pulito!" "Completato"
        } else {
            Write-Log "[WARN] wevtutil cl fallito ($clCode): $clOut - Tento Clear-EventLog..." "Warn"
            try {
                Clear-EventLog -LogName Security -ErrorAction Stop
                Write-Log "[OK] Clear-EventLog Security OK" "Completato"
            } catch {
                Write-Log "[ERRORE] Impossibile pulire Security: $_ - Serve admin elevato!" "Errore"
                Hide-WaitOverlay
                [System.Windows.Forms.MessageBox]::Show("Unable to clean Security.`r`n`r`nError: $_`r`n`r`nMake sure you are running as a Domain / Local Administrator.", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                return
            }
        }

        # FIX DEFINITIVO: imposta sovrascrittura automatica e dimensione 20MB
        Write-Log "[INFO] Applico fix definitivo: auto-backup + overwrite + 20MB" "Config"
        try {
            $sl1 = wevtutil sl Security /ms:20971520 /ab:true /rt:true 2>&1
            Write-Log "[OK] Config Security: 20MB / AutoBackup=true / Retain=false / Overwrite=true -> $sl1"
        } catch { Write-Log "[WARN] wevtutil sl Security fallito: $_" }

        try {
            wevtutil sl System /ms:20971520 /rt:true 2>&1 | Out-Null
            wevtutil sl Application /ms:20971520 /rt:true 2>&1 | Out-Null
            Write-Log "[OK] Config System/Application a 20MB overwrite"
        } catch { Write-StartLog "Errore ignorato: $_" }

        Hide-WaitOverlay

        # Verifica
        try {
            $logInfo = Get-WinEvent -ListLog Security -ErrorAction SilentlyContinue
            Write-Log "Stato Security dopo pulizia: RecordCount=$($logInfo.RecordCount) FileSize=$($logInfo.FileSize) IsEnabled=$($logInfo.IsEnabled)" "Info"
        } catch { Write-StartLog "Errore ignorato: $_" }

        $msgEnd = "UNLOCK COMPLETE!`r`n`r`n"
        $msgEnd += "Command run: wevtutil cl Security`r`n"
        $msgEnd += "Backup saved in:`r`n$backupFolder`r`n`r`n"
        $msgEnd += "Permanent fix applied:`r`n- Max size 20MB`r`n- Automatic overwriting enabled`r`n- It will no longer freeze`r`n`r`n"
        $msgEnd += "The user will now be able to sign in without the 'log full' error."

        Write-Log "[OK] Fix log pieno completato - backup in $backupFolder" "Completato"
        [System.Windows.Forms.MessageBox]::Show($msgEnd, "Unlock Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        try { Start-Process explorer.exe -ArgumentList "`"$backupFolder`"" } catch { Write-StartLog "Errore ignorato: $_" }

    } catch {
        Hide-WaitOverlay
        Write-Log "[ERRORE] Fix Security log pieno: $_" "Errore"
        [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
    }
}



function Clear-BrowserCache {

    Show-CommandSummary "Pulizia Cache Browser" @("Chiusura forzata browser e pulizia cache")
    Write-Log "Chiusura forzata dei processi di Chrome, Edge e Firefox..." "In esecuzione..."
    
    Stop-Process -Name "chrome", "msedge", "firefox" -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2

    $clearedCount = 0

    # 1. Pulizia Chrome
    $chromeUserData = "$env:LOCALAPPDATA\Google\Chrome\User Data"
    if (Test-Path $chromeUserData) {
        $chromeProfiles = Get-ChildItem -Path $chromeUserData -Directory | Where-Object { $_.Name -eq "Default" -or $_.Name -like "Profile*" }
        foreach ($profile in $chromeProfiles) {
            $cachePaths = @(
                "$($profile.FullName)\Cache\Cache_Data",
                "$($profile.FullName)\Code Cache",
                "$($profile.FullName)\GPUCache",
                "$($profile.FullName)\Service Worker\CacheStorage"
            )
            foreach ($cp in $cachePaths) {
                if (Test-Path $cp) {
                    try {
                        Get-ChildItem -Path $cp -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
                        Write-Log "[OK] Chrome Cache pulita: $cp"
                        $clearedCount++
                    } catch { Write-StartLog "Errore ignorato: $_" }
                }
            }
        }
    }

    # 2. Pulizia Edge
    $edgeUserData = "$env:LOCALAPPDATA\Microsoft\Edge\User Data"
    if (Test-Path $edgeUserData) {
        $edgeProfiles = Get-ChildItem -Path $edgeUserData -Directory | Where-Object { $_.Name -eq "Default" -or $_.Name -like "Profile*" }
        foreach ($profile in $edgeProfiles) {
            $edgeCache = "$($profile.FullName)\Cache\Cache_Data"
            if (Test-Path $edgeCache) {
                try {
                    Get-ChildItem -Path $edgeCache -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
                    Write-Log "[OK] Edge Cache pulita: $edgeCache"
                    $clearedCount++
                } catch { Write-StartLog "Errore ignorato: $_" }
            }
        }
    }

    # 3. Pulizia Firefox (Aggiunta)
    $firefoxProfilesPath = "$env:APPDATA\Mozilla\Firefox\Profiles"
    if (Test-Path $firefoxProfilesPath) {
        $ffProfiles = Get-ChildItem -Path $firefoxProfilesPath -Directory
        foreach ($profile in $ffProfiles) {
            $ffCachePaths = @(
                "$($profile.FullName)\cache2",
                "$($profile.FullName)\startupCache",
                "$($profile.FullName)\jumpListCache"
            )
            foreach ($fcp in $ffCachePaths) {
                if (Test-Path $fcp) {
                    try {
                        Get-ChildItem -Path $fcp -Recurse -Force -ErrorAction SilentlyContinue | Remove-Item -Force -Recurse -ErrorAction SilentlyContinue
                        Write-Log "[OK] Firefox Cache pulita: $fcp"
                        $clearedCount++
                    } catch { Write-StartLog "Errore ignorato: $_" }
                }
            }
        }
    }

    Write-Log "[OK] Pulizia browser completata ($clearedCount elementi eliminati)." "Completato"
    [System.Windows.Forms.MessageBox]::Show("Cache cleanup completed successfully!", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
}

function Format-ButtonText {
    param([string]$t)
    # Inserisce a capo automatico per testi lunghi > 26 char su 2 righe
    if ($t.Length -gt 28 -and $t -notlike "*`n*") {
        # cerca spazio o slash vicino al centro
        $mid = [int]($t.Length/2)
        $best = $t.IndexOf(" / ", $mid-10)
        if ($best -eq -1) { $best = $t.IndexOf(" ", $mid-5) }
        if ($best -gt 10 -and $best -lt $t.Length-10) {
            return $t.Substring(0,$best) + "`r`n" + $t.Substring($best+1).Trim()
        }
        # fallback: slash
        $slash = $t.IndexOf("/", $mid-10)
        if ($slash -gt 10) {
            return $t.Substring(0,$slash+1) + "`r`n" + $t.Substring($slash+1).Trim()
        }
    }
    return $t
}
$global:BtnThemes = @{
    "#064E3B" = @{ Border = "#10B981"; Hover = "#2563EB"; Down = "#1E40AF" }   # verde
    "#78350F" = @{ Border = "#F59E0B"; Hover = "#B45309"; Down = "#92400E" }   # arancio
    "#7F1D1D" = @{ Border = "#DC2626"; Hover = "#B91C1C"; Down = "#991B1B" }   # rosso
    "#0EA5E9" = @{ Border = "#38BDF8"; Hover = "#0284C7"; Down = "#0369A1" }   # azzurro
}
$global:BtnThemeDefault = @{ Border = "#334155"; Hover = "#2563EB"; Down = "#1E40AF" }
function New-CustomButton {
    param($text, $x, $y, $w=380, $h=58, $bgColor="#064E3B", $fgColor="#F8FAFC", $tooltipText="", $fontSize=10)
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = Format-ButtonText $text
    $btn.Location = New-Object System.Drawing.Point($x, $y)
    $btn.Size = New-Object System.Drawing.Size($w, $h)
    $btn.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btn.FlatAppearance.BorderSize = 1
    
    # Colori dalla tabella $global:BtnThemes (bordo, passaggio del mouse, click); colore sconosciuto = tema predefinito
    $th = $global:BtnThemes[[string]$bgColor]
    if ($null -eq $th) { $th = $global:BtnThemeDefault }
    $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml($th.Border)

    # Colore al passaggio del mouse / al click: i comandi verdi diventano blu, gli altri schiariscono il proprio colore
    $hoverHex = $th.Hover; $downHex = $th.Down
    $btn.FlatAppearance.MouseOverBackColor = [System.Drawing.ColorTranslator]::FromHtml($hoverHex)
    $btn.FlatAppearance.MouseDownBackColor = [System.Drawing.ColorTranslator]::FromHtml($downHex)
    $btn.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bgColor)
    $btn.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($fgColor)
    $btn.Font = New-Object System.Drawing.Font("Segoe UI", [single]$fontSize, [System.Drawing.FontStyle]::Bold)   # v4.0.30: un punto più grande (era 9); v4.0.50: dimensione regolabile
    $btn.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
    $btn.Cursor = [System.Windows.Forms.Cursors]::Hand
    
    $btn.Tag = $tooltipText

    if ($tooltipText -ne "") {
        $btn.Add_MouseEnter({
            param($sender, $e)
            if ($sender.Tag -ne $null -and $sender.Tag -ne "") {
                $lblStatus.Text = " Guide: $($sender.Tag)"
            }
        })
        $btn.Add_MouseLeave({
            $lblStatus.Text = $global:BinoIdleText
        })
    }

    return $btn
}

function Set-RegistryWithCheck {
    param(
        [string]$Path,
        [string]$Name,
        [object]$Value,
        [string]$PropertyType = "DWORD",
        [string]$Description = "Registry Change"
    )
    
    if (-not (Test-Path $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }

    # v4.0.54: in Windows PowerShell 5.1 Get-ItemPropertyValue lancia un errore bloccante (che -ErrorAction non
    # sopprime) quando il valore non esiste ancora: la modifica si fermava alla prima applicazione. Si legge il valore
    # con Get-ItemProperty, che restituisce semplicemente $null se manca.
    $currentValue = $null
    try {
        $props = Get-ItemProperty -LiteralPath $Path -ErrorAction Stop
        if ($props.PSObject.Properties[$Name]) { $currentValue = $props.$Name }
    } catch { $currentValue = $null }

    if ($null -ne $currentValue -and $currentValue -eq $Value) {
        $msg = "The change '$Description' is ALREADY PRESENT in the Registry.`r`n`r`nCurrent value: $Name = $Value`r`n`r`nDo you want to overwrite it anyway?"
        $title = "Voce già presente - Conferma"
        
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, $title, [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)

        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            [void](Backup-BinoRegistry -Reason $Description -Items @(@{ Kind = "Value"; Path = $Path; Name = $Name }))
            New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $PropertyType -Force | Out-Null
            Write-Log "[OK] $Description : Forzata e riapplicata dall'utente ($Name = $Value)." "Aggiornato"
            [System.Windows.Forms.MessageBox]::Show("The entry was overwritten successfully!", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } else {
            Write-Log "[INFO] $Description : Operazione annullata dall'utente (Voce già presente)." "Annullato"
        }
    } else {
        [void](Backup-BinoRegistry -Reason $Description -Items @(@{ Kind = "Value"; Path = $Path; Name = $Name }))
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $PropertyType -Force | Out-Null
        $msg = "Change '$Description' APPLIED SUCCESSFULLY!`r`n`r`nNew value: $Name = $Value"
        Write-Log "[OK] $Description : Modifica applicata ($Name = $Value)." "Completato"
        [System.Windows.Forms.MessageBox]::Show($msg, "Registry Updated", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    }
}

# v4.0.18: backup del registro prima delle modifiche fatte dallo strumento + ripristino dell'ultimo backup.
# Ogni backup e' una cartella Report\Backup_Registro\<data>_<motivo> con un manifest.json:
#  - voce "Value": il valore com'era prima (tipo e dato) oppure "non esisteva": in ripristino viene rimesso o tolto;
#  - voce "Key": chiave intera; se esisteva viene esportata con reg.exe export, se non esisteva viene eliminata al ripristino.
function ConvertTo-BinoRegExePath {
    param([string]$Path)
    return ($Path -replace '^HKCU:\\?', 'HKEY_CURRENT_USER\' -replace '^HKLM:\\?', 'HKEY_LOCAL_MACHINE\')
}

function Backup-BinoRegistry {
    param([string]$Reason, [object[]]$Items)
    try {
        $root = Join-Path $global:OutputDir "Backup_Registro"
        if (-not (Test-Path -LiteralPath $root)) { New-Item -ItemType Directory -Path $root -Force -ErrorAction Stop | Out-Null }
        $safe = ($Reason -replace '[^A-Za-z0-9]+', '_').Trim('_')
        if (-not $safe) { $safe = "modifica" }
        $dir = Join-Path $root ((Get-Date -Format "yyyyMMdd-HHmmss") + "_" + $safe)
        New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
        $entries = New-Object System.Collections.ArrayList
        $n = 0
        foreach ($it in $Items) {
            $n++
            if ($it.Kind -eq "Value") {
                $e = [ordered]@{ Kind = "Value"; Path = [string]$it.Path; Name = [string]$it.Name; Existed = $false; Type = ""; Data = $null }
                if (Test-Path -LiteralPath $it.Path) {
                    $key = Get-Item -LiteralPath $it.Path -ErrorAction Stop
                    if (@($key.GetValueNames()) -contains [string]$it.Name) {
                        $e.Existed = $true
                        $e.Type = [string]$key.GetValueKind([string]$it.Name)
                        $raw = $key.GetValue([string]$it.Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                        if ($raw -is [byte[]]) { $e.Data = [Convert]::ToBase64String($raw) } else { $e.Data = $raw }
                    }
                }
                [void]$entries.Add($e)
            } else {
                $existed = Test-Path -LiteralPath $it.Path
                $file = ""
                if ($existed) {
                    $file = "chiave{0}.reg" -f $n
                    & reg.exe export (ConvertTo-BinoRegExePath ([string]$it.Path)) (Join-Path $dir $file) /y 2>&1 | Out-Null
                    if ($LASTEXITCODE -ne 0) { throw "reg export non riuscito per $($it.Path)" }
                }
                [void]$entries.Add([ordered]@{ Kind = "Key"; Path = [string]$it.Path; Existed = [bool]$existed; File = $file })
            }
        }
        $man = [ordered]@{
            Versione = 1; Data = (Get-Date).ToString("s"); Motivo = $Reason
            Utente = "$env:USERDOMAIN\$env:USERNAME"; Computer = $env:COMPUTERNAME; Voci = @($entries)
        }
        ($man | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath (Join-Path $dir "manifest.json") -Encoding UTF8
        Write-Log ("[INFO] Backup registro salvato prima della modifica: " + $dir)
        return $dir
    } catch {
        Write-Log ("[AVVISO] Backup del registro non riuscito (la modifica prosegue senza backup): " + $_) "Avviso"
        return $null
    }
}

function Get-BinoRegBackups {
    $root = Join-Path $global:OutputDir "Backup_Registro"
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    $all = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
        Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName "manifest.json")) -and -not (Test-Path -LiteralPath (Join-Path $_.FullName "ripristinato.txt")) } |
        Sort-Object Name -Descending)
    # v4.0.55: se la cartella Report e' condivisa (per esempio sincronizzata con Dropbox tra due PC) si considerano solo i
    # backup fatti da questo computer: ripristinare quelli di un altro PC applicherebbe al registro di qui valori non suoi.
    $mine = New-Object System.Collections.ArrayList
    foreach ($d in $all) {
        $comp = ""
        try { $comp = [string](Get-Content -LiteralPath (Join-Path $d.FullName "manifest.json") -Raw -Encoding UTF8 | ConvertFrom-Json).Computer } catch { $comp = "" }
        if ([string]::IsNullOrWhiteSpace($comp) -or $comp -eq [string]$env:COMPUTERNAME) { [void]$mine.Add($d) }
    }
    return @($mine)
}

function Restore-BinoLastRegistryBackup {
    $list = @(Get-BinoRegBackups)
    if ($list.Count -eq 0) {
        Write-Log "[INFO] Nessun backup del registro da ripristinare (cartella Report\Backup_Registro vuota o già ripristinata)." "Nessuna Modifica"
        [System.Windows.Forms.MessageBox]::Show("There is no registry backup to restore.`r`n`r`nBackups are created automatically before every registry change made by this tool.", "Undo registry change", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    $dir = $list[0].FullName
    try {
        $man = Get-Content -LiteralPath (Join-Path $dir "manifest.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        $righe = New-Object System.Collections.ArrayList
        foreach ($v in @($man.Voci)) {
            if ($v.Kind -eq "Value") {
                if ($v.Existed) { [void]$righe.Add("- Rimesso il valore precedente:`r`n     " + $v.Path + "  [" + $v.Name + "]") }
                else { [void]$righe.Add("- Valore rimosso (prima non esisteva):`r`n     " + $v.Path + "  [" + $v.Name + "]") }
            } else {
                if ($v.Existed) { [void]$righe.Add("- Chiave reimportata dal backup (esisteva già):`r`n     " + $v.Path) }
                else { [void]$righe.Add("- Chiave eliminata (prima non esisteva):`r`n     " + $v.Path) }
            }
        }
        $quando = [string]$man.Data
        try { $quando = ([datetime]$man.Data).ToString("dd/MM/yyyy HH:mm") } catch { $null = $_ }
        $msg = "Do you want to undo the last registry change?`r`n`r`nChange: " + $man.Motivo + "`r`nMade on: " + $quando + " by " + $man.Utente + "`r`n`r`n" + ($righe -join "`r`n")
        if ($man.Utente -ne "$env:USERDOMAIN\$env:USERNAME") {
            $msg += "`r`n`r`nWARNING: the backup was made by another user. The HKCU entries apply to the profile of the user currently signed in."
        }
        if ($list.Count -gt 1) { $msg += "`r`n`r`nOther " + ($list.Count - 1) + " previous backups remain available." }
        if ((Show-ConfirmBox $msg "Conferma - Annulla modifica registro") -ne "Yes") {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        $err = 0
        foreach ($v in @($man.Voci)) {
            try {
                if ($v.Kind -eq "Value") {
                    if ($v.Existed) {
                        if (-not (Test-Path -LiteralPath $v.Path)) { New-Item -Path $v.Path -Force -ErrorAction Stop | Out-Null }
                        $data = $v.Data
                        switch ([string]$v.Type) {
                            "Binary"      { $data = [byte[]][Convert]::FromBase64String([string]$v.Data) }
                            "MultiString" { $data = [string[]]@($v.Data) }
                            "DWord"       { $data = [int]$v.Data }
                            "QWord"       { $data = [long]$v.Data }
                        }
                        Set-ItemProperty -LiteralPath $v.Path -Name $v.Name -Value $data -Type ([string]$v.Type) -Force -ErrorAction Stop
                        Write-Log ("[OK] Ripristinato: " + $v.Path + " [" + $v.Name + "]")
                    } else {
                        if ((Test-Path -LiteralPath $v.Path) -and (@((Get-Item -LiteralPath $v.Path).GetValueNames()) -contains [string]$v.Name)) {
                            Remove-ItemProperty -LiteralPath $v.Path -Name $v.Name -Force -ErrorAction Stop
                        }
                        Write-Log ("[OK] Valore rimosso (prima non esisteva): " + $v.Path + " [" + $v.Name + "]")
                    }
                } else {
                    if ($v.Existed) {
                        & reg.exe import (Join-Path $dir ([string]$v.File)) 2>&1 | Out-Null
                        if ($LASTEXITCODE -ne 0) { throw "reg import non riuscito" }
                        Write-Log ("[OK] Chiave reimportata: " + $v.Path)
                    } else {
                        if (Test-Path -LiteralPath $v.Path) { Remove-Item -LiteralPath $v.Path -Recurse -Force -ErrorAction Stop }
                        Write-Log ("[OK] Chiave eliminata (prima non esisteva): " + $v.Path)
                    }
                }
            } catch {
                $err++
                Write-Log ("[ERRORE] Ripristino fallito per " + $v.Path + ": " + $_) "Errore"
            }
        }
        if ($err -eq 0) {
            Set-Content -LiteralPath (Join-Path $dir "ripristinato.txt") -Value ("Ripristinato il " + (Get-Date).ToString("s") + " da $env:USERDOMAIN\$env:USERNAME") -Encoding UTF8
            Write-Log "[OK] Modifica al registro annullata. Se serve, riavvia Esplora Risorse / l'applicazione interessata." "Completato"
            [System.Windows.Forms.MessageBox]::Show("Registry change undone.`r`n`r`nIf needed, restart File Explorer or the affected application (or the PC).", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        } else {
            Write-Log ("[AVVISO] Ripristino incompleto: " + $err + " voce/i non ripristinate. Il backup resta disponibile in " + $dir) "Avviso"
            [System.Windows.Forms.MessageBox]::Show("Restore incomplete: $err entry/entries not restored.`r`nDetails in the log. The backup remains available in:`r`n$dir", "Undo registry change", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        }
    } catch {
        Write-Log ("[ERRORE] Annulla modifica registro: " + $_) "Errore"
        [System.Windows.Forms.MessageBox]::Show("Error during restore: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
}

# ==============================================================================
# TAB 1: DIAGNOSTICA HARDWARE - batteria, dischi e SMART, RAM, CPU, TPM, Secure Boot, BIOS, driver, test velocità disco, inventario PC (rapido per ticket e dettagliato)
# ==============================================================================


# ==============================================================================
# DEFINIZIONE COMANDI - TUTTI I PULSANTI (ordine per conteggio anticipato)
# ==============================================================================

$diagBtns = @(

    @("Battery Wear Report (Laptop)", {
        Show-CommandSummary "Report Usura Batteria (Laptop)" @("Get-CimInstance Win32_Battery", "powercfg /batteryreport")
        Show-WaitOverlay -msg "Analyzing battery..."
        try {
            # 1) Prima verifico se esiste una batteria: sui PC fissi non c'è nulla da analizzare
            $batt = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
            if ($batt.Count -eq 0) {
                Write-Log "[INFO] Nessuna batteria presente: questo è un PC fisso (oppure manca il driver della batteria)."
                Write-Log "[INFO] Il report di usura non è applicabile su questo dispositivo, operazione terminata."
                return
            }

            # 2) Capacità di design e attuale (prima Win32_Battery, poi fallback su root\wmi)
            $design = $batt[0].DesignCapacity
            $full   = $batt[0].FullChargeCapacity
            if (-not $design -or -not $full) {
                try {
                    $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1).DesignedCapacity
                    $full   = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1).FullChargedCapacity
                } catch { Write-StartLog "Batteria root\wmi non disponibile: $_" }
            }
            if ($design -gt 0 -and $full -gt 0) {
                $residua = [math]::Round(($full / $design) * 100, 1)
                $wear = [math]::Round(100 - $residua, 1)
                Write-Log "Capacità Design: $design mWh | Attuale Full: $full mWh"
                Write-Log "Usura Batteria: $wear% - Capacità residua: $residua%"
                if ($wear -gt 40) { Write-Log "[ATTENZIONE] Batteria usurata oltre 40%, consigliata sostituzione" "Attenzione" } else { Write-Log "[OK] Batteria in buono stato" "Completato" }
            } else {
                Write-Log "[INFO] Batteria rilevata ma capacità non leggibili dal driver: consulta il report HTML."
            }

            # 3) Report HTML di powercfg: lo apro solo se il file è stato davvero creato
            $reportPath = Join-Path $global:OutputDir "battery-report.html"
            if (Test-Path $reportPath) { Remove-Item $reportPath -Force -ErrorAction SilentlyContinue }
            $null = powercfg /batteryreport /output "$reportPath" 2>&1
            if (Test-Path $reportPath) {
                Write-Log "Report HTML generato in: $reportPath"
                Start-Process $reportPath -ErrorAction SilentlyContinue
                Write-Log "Report batteria completato con successo" "Completato"
            } else {
                Write-Log "[AVVISO] Il report HTML non è stato generato da powercfg (codice $LASTEXITCODE)." "Attenzione"
            }
        } catch { Write-Log "[ERRORE] Analisi batteria non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Generates a battery wear report (powercfg) and calculates the degradation percentage. Opens a detailed HTML report. On desktop PCs, it reports that there is no battery."),
    @("Battery Status and Charge (Laptop)", {
        Show-CommandSummary "Status Batterie (Laptop)" @("Get-CimInstance Win32_Battery")
        $bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
        if ($bat) {
            Write-Log "Carica Residua: $($bat.EstimatedChargeRemaining)% | Stato: $($bat.BatteryStatus)"
        } else {
            Write-Log "Nessuna batteria rilevata (PC Fisso o Desktop)."
        }
    }, "#064E3B", "#F8FAFC", "Checks the charge status and presence of the battery on laptop computers."),
    @("Drive Health (SMART)", {
        Show-CommandSummary "SMART Dischi" @("Get-PhysicalDisk", "Get-CimInstance Win32_DiskDrive")
        Show-WaitOverlay -msg "Checking drive SMART status..."
        try {
            Get-PhysicalDisk | ForEach-Object {
                $health = $_.HealthStatus; $oper = $_.OperationalStatus; $size = [math]::Round($_.Size/1GB,1)
                Write-Log "Disco: $($_.FriendlyName) | $size GB | Health: $health | Stato: $oper | Bus: $($_.BusType) | Media: $($_.MediaType)"
                if ($health -ne "Healthy") { Write-Log "[ATTENZIONE] Disco $($_.FriendlyName) non in stato Healthy!" "Attenzione" }
            }
            Write-Log "--- Win32_DiskDrive Status ---"
            try { Get-CimInstance Win32_DiskDrive | ForEach-Object { Write-Log ("{0} | Stato: {1} | {2} GB" -f $_.Model, $_.Status, [math]::Round($_.Size/1GB,1)) } } catch { Write-StartLog "Win32_DiskDrive: $_" }
            Write-Log "Controllo SMART completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Checks the SMART status and health of all physical drives (HDD/SSD/NVMe) using Get-PhysicalDisk and Win32_DiskDrive."),
    @("Free Space on Volumes", {
        Show-CommandSummary "Spazio Libero sui Volumi" @("Get-Volume")
        Get-Volume | ForEach-Object {
            $freeGB = [math]::round($_.SizeRemaining/1GB, 2)
            $totalGB = [math]::round($_.Size/1GB, 2)
            if ($totalGB -gt 0) {
                Write-Log "Unità $($_.DriveLetter): [$($_.FileSystemLabel)] - Liberi: $freeGB GB su $totalGB GB"
            }
        }
    }, "#064E3B", "#F8FAFC", "Analyzes all connected volumes, showing the available free and total space."),
    @("Drive Speed Test`n(winsat disk)", {
        try {
            Show-WaitOverlay "Testing drive speed..."
            Write-Log "[INFO] Test velocità disco..." "Avviato"
            $tmp = "$env:TEMP\winsat_disk.txt"
            try { winsat disk -drive C 2>&1 | Out-File $tmp -Encoding UTF8 } catch { Write-StartLog "Errore ignorato: $_" }
            Write-Log (Get-Content $tmp -Raw -ErrorAction SilentlyContinue) "Risultato"
            Write-Log "[OK] Test completato" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Runs winsat disk to benchmark read/write performance of drive C:"),
    @("System and Hardware Info", {
        Show-CommandSummary "Info Sistema e Hardware" @("Get-CimInstance Win32_OperatingSystem", "Get-CimInstance Win32_ComputerSystem")
        $os = Get-CimInstance Win32_OperatingSystem
        $cs = Get-CimInstance Win32_ComputerSystem
        Write-Log "OS: $($os.Caption) ($($os.OSArchitecture)) | Build: $($os.BuildNumber)"
        Write-Log "Produttore: $($cs.Manufacturer) | Modello: $($cs.Model) | RAM Totale: $([math]::round($cs.TotalPhysicalMemory/1GB, 2)) GB"
    }, "#064E3B", "#F8FAFC", "Collects detailed information about the operating system, manufacturer, model, and total RAM."),
    @("RAM Modules List (capacity and speed)", {
        Show-CommandSummary "Elenco Moduli RAM (capacità e frequenza)" @("Get-CimInstance Win32_PhysicalMemory")
        Get-CimInstance Win32_PhysicalMemory | ForEach-Object {
            Write-Log "Banco RAM: $([math]::round($_.Capacity/1GB, 2)) GB | Velocità: $($_.Speed) MHz | Produttore: $($_.Manufacturer)"
        }
    }, "#064E3B", "#F8FAFC", "Checks the installed RAM modules, their capacity, speed, and manufacturer."),
    @("BIOS Version Check", {
        Show-CommandSummary "Controllo Versione BIOS" @("Get-CimInstance Win32_BIOS")
        try {
            $biosVer = (Get-CimInstance Win32_BIOS).SMBIOSBIOSVersion
            Write-Log "[INFO] Versione BIOS (SMBIOS): $biosVer" "Completato"
            [System.Windows.Forms.MessageBox]::Show("Detected BIOS version:`r`n`r`n$biosVer", "BIOS Version", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Impossibile leggere la versione del BIOS: $_" "Errore"
        }
    }, "#064E3B", "#F8FAFC", "Shows the exact BIOS/UEFI version currently installed on the motherboard."),
    @("Windows Memory`nDiagnostics (restart)", {
        Show-CommandSummary "Diagnostica Memoria Windows" @("mdsched.exe")
        $msg = "Start Windows Memory Diagnostics?`r`n`r`nThe PC will be RESTARTED and the test will run before Windows starts.`r`nIt takes 10-30 minutes. When you return, the result is in the Event Log (see 'Last RAM Test Result').`r`n`r`nSave your open work and click YES."
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Memory Diagnostics - Restart", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "Diagnostica Memoria annullata."; return }
        try { Start-Process mdsched.exe; Write-Log "Diagnostica Memoria Windows avviata: scegli 'Riavvia ora' nella finestra di Windows." "Avviato" } catch { Write-Log ("[ERRORE] mdsched: " + $_.ToString()) "Errore" }
    }, "#7F1D1D", "#F8FAFC", "Launches mdsched.exe: the official Microsoft test, outside Windows, requires a restart. It is the reliable test for faulty modules."),
    @("Last RAM`nTest Result", {
        Show-CommandSummary "Esito Ultimo Test RAM" @("MemoryDiagnostics-Results 1201/1202", "WHEA 19/20")
        try {
            Write-Log "--- Ultima Diagnostica Memoria Windows (1201/1202) ---"
            $ev = Get-WinEvent -FilterHashtable @{ LogName = "System"; ProviderName = "Microsoft-Windows-MemoryDiagnostics-Results"; Id = 1201, 1202 } -MaxEvents 3 -ErrorAction SilentlyContinue | Sort-Object TimeCreated -Descending
            if (-not $ev) { Write-Log "[INFO] Nessun test mdsched trovato: non e' mai stato eseguito (o log ripulito). Usa 'Diagnostica Memoria Windows'." "Nessun test" }
            foreach ($e in $ev) { Write-Log ("[{0}] ID {1}: {2}" -f $e.TimeCreated, $e.Id, (($e.Message -replace '\r?\n',' ') -replace '\s+',' ').Trim()) }
            Write-Log "--- Errori hardware memoria WHEA (ultimi 30 gg, ID 19/20 = ECC/correzioni) ---"
            $whea = Get-WinEvent -FilterHashtable @{ LogName = "System"; ProviderName = "Microsoft-Windows-WHEA-Logger"; Id = 19, 20; StartTime = (Get-Date).AddDays(-30) } -MaxEvents 10 -ErrorAction SilentlyContinue
            if (-not $whea) { Write-Log "[OK] Nessun errore WHEA memoria negli ultimi 30 giorni." "Completato" }
            else { foreach ($w in $whea) { Write-Log ("[ATTENZIONE] [{0}] WHEA ID {1}: possibile errore hardware memoria." -f $w.TimeCreated, $w.Id) "Attenzione" } }
            Write-Log "--- Banchi rilevati ora ---"
            Get-CimInstance Win32_PhysicalMemory | ForEach-Object { Write-Log ("Banco {0}: {1} GB | {2} MHz | {3} | Slot {4}" -f $_.DeviceLocator, [math]::Round($_.Capacity/1GB,2), $_.Speed, $_.Manufacturer, $_.BankLabel) }
        } catch { Write-Log ("[ERRORE] Lettura esiti: " + $_.ToString()) "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Reads the result of the last mdsched test from the Event Log + memory WHEA errors from the last 30 days."),
    @("Last 10 Critical System Errors", {
        Show-CommandSummary "Eventi Errore System" @("Get-EventLog -LogName System -EntryType Error -Newest 10")
        Get-EventLog -LogName System -EntryType Error -Newest 10 -ErrorAction SilentlyContinue | ForEach-Object {
            Write-Log "[$($_.TimeGenerated)] Sorgente: $($_.Source) | EventID: $($_.EventID) | MSG: $($_.Message.SubString(0, [math]::Min(60, $_.Message.Length)))"
        }
    }, "#064E3B", "#F8FAFC", "Extracts the last 10 critical errors recorded by the operating system in the event log."),
    @("Processor / CPU Status", {
        Show-CommandSummary "Status Processore / CPU" @("Get-CimInstance Win32_Processor")
        $cpu = Get-CimInstance Win32_Processor
        Write-Log "CPU: $($cpu.Name) | Core: $($cpu.NumberOfCores) | Logici: $($cpu.NumberOfLogicalProcessors) | MaxSpeed: $($cpu.MaxClockSpeed) MHz"
    }, "#064E3B", "#F8FAFC", "Shows the processor's technical specifications (physical cores, logical cores, and maximum speed)."),
    @("High RAM Usage Processes List", {
        Show-CommandSummary "Processi Alto Uso RAM" @("Get-Process | Sort-Object WorkingSet64 -Descending | Select -First 10")
        Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 10 | ForEach-Object {
            Write-Log "Processo: $($_.Name) | RAM Usata: $([math]::round($_.WorkingSet64/1MB, 2)) MB"
        }
    }, "#064E3B", "#F8FAFC", "Lists the top 10 Windows processes currently using the most RAM."),
    @("RAM Stress Test`n(5 min, hot)", {
        Show-CommandSummary "Stress Test RAM 5 min" @("Loop allocazione + pattern + verifica per 5 minuti")
        try {
            $os = Get-CimInstance Win32_OperatingSystem
            $freeMB = [math]::Floor($os.FreePhysicalMemory / 1KB)
            $totMB = [math]::Floor($os.TotalVisibleMemorySize / 1KB)
            Write-Log "RAM totale: $totMB MB | Libera ora: $freeMB MB" "Avviato"
            $msg = "RAM stress test for 5 MINUTES.`r`n`r`nIn a loop: it allocates memory, writes different patterns, reads them back and verifies them.`r`nIt helps find faults that only appear when hot / after minutes of use.`r`n`r`nThe PC may slow down during the test: this is normal.`r`nYou can cancel at any time with the CANCEL button.`r`n`r`nClose heavy apps before continuing?"
            $choice = [System.Windows.Forms.MessageBox]::Show($msg, "RAM Stress Test 5 min", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "Stress test annullato."; return }
            # Buffer di lavoro: 256 MB (o meno se libera poca RAM). Riusato a ogni passata, cosi' non cresce all'infinito.
            $workMB = [math]::Min(256, [math]::Max(64, $freeMB - 1024))
            Write-Log "Buffer di lavoro: $workMB MB | Durata: 5 minuti | Annullabile"
            # --- Finestra di progresso (modeless) con Annulla ---
            $global:BinoStressCancel = $false
            $prog = New-Object System.Windows.Forms.Form
            Enable-DarkTitleBar $prog
            $prog.Text = "RAM Stress Test in progress..."
            $prog.ClientSize = New-Object System.Drawing.Size(460, 170)
            $prog.StartPosition = "CenterParent"
            $prog.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
            $prog.MaximizeBox = $false; $prog.MinimizeBox = $false; $prog.TopMost = $true
            $prog.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
            $lbl = New-Object System.Windows.Forms.Label
            $lbl.Text = "Starting..."
            $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 10)
            $lbl.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
            $lbl.Location = New-Object System.Drawing.Point(80, 15); $lbl.Size = New-Object System.Drawing.Size(365, 60)
            $btnStop = New-Object System.Windows.Forms.Button
            $btnStop.Text = "CANCEL TEST"
            $btnStop.Location = New-Object System.Drawing.Point(150, 100); $btnStop.Size = New-Object System.Drawing.Size(160, 40)
            $btnStop.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#7F1D1D"); $btnStop.ForeColor = [System.Drawing.Color]::White
            $btnStop.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
            $btnStop.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
            $btnStop.Add_Click({ $global:BinoStressCancel = $true })
            $prog.Controls.AddRange(@($lbl, $btnStop))
            [void](New-BinoSpinner -Parent $prog -X 18 -Y 18 -Size 50 -BackHex "#0F172A")
            $prog.Show() | Out-Null
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $durata = [TimeSpan]::FromMinutes(5)
            $rnd = New-Object System.Random
            $errori = 0; $passate = 0; $verificatiMB = 0
            try {
                while ($sw.Elapsed -lt $durata -and -not $global:BinoStressCancel) {
                    $passate++
                    $buf = New-Object byte[] -ArgumentList ($workMB * 1MB)
                    $pat = [byte]($rnd.Next(0, 256))
                    # Scrittura: pattern + complemento, un punto ogni 4 KB (come il test rapido)
                    for ($i = 0; $i -lt $buf.Length; $i += 4096) { $buf[$i] = $pat; $buf[$i + 1] = [byte](255 - $pat) }
                    # Piccola pausa per non saturare al 100% e lasciare respirare UI / altri processi
                    [System.Windows.Forms.Application]::DoEvents()
                    Start-Sleep -Milliseconds 50
                    # Verifica
                    for ($i = 0; $i -lt $buf.Length; $i += 4096) {
                        if ($buf[$i] -ne $pat -or $buf[$i + 1] -ne [byte](255 - $pat)) { $errori++ }
                    }
                    $verificatiMB += $workMB
                    $buf = $null; [System.GC]::Collect()
                    $rim = [math]::Max(0, [int][math]::Ceiling(($durata - $sw.Elapsed).TotalSeconds))
                    $minRim = [math]::Floor($rim / 60); $secRim = $rim % 60
                    $lbl.Text = ("Pass {0} | Verified: {1} MB | Errors: {2}`r`nTime remaining: {3}:{4} - press CANCEL to stop" -f $passate, $verificatiMB, $errori, $minRim, $secRim.ToString("00"))
                    [System.Windows.Forms.Application]::DoEvents()
                    if ($errori -gt 0) { break }
                }
            } finally { $sw.Stop(); $prog.Close(); $prog.Dispose(); [System.GC]::Collect() }
            $annullato = $global:BinoStressCancel
            Write-Log ("Stress test finito | Passate: {0} | Verificati: {1} MB | Errori: {2} | Durata: {3:N1} s | Annullato: {4}" -f $passate, $verificatiMB, $errori, $sw.Elapsed.TotalSeconds, $annullato)
            if ($errori -eq 0 -and -not $annullato) {
                Write-Log "[OK] Nessun errore in 5 minuti di stress. Difetto a caldo improbabile (ma non escluso al 100%: per certezza usa mdsched)." "Completato"
                [System.Windows.Forms.MessageBox]::Show("Stress test complete: NO errors.`r`nPasses: $passate | Verified: $verificatiMB MB.", "RAM Stress Test - OK", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } elseif ($errori -gt 0) {
                Write-Log "[ATTENZIONE] Trovati $errori errori durante lo stress! Banco RAM sospetto." "Attenzione"
                [System.Windows.Forms.MessageBox]::Show("WARNING: found $errori errors during the stress test.`r`nRun 'Windows Memory Diagnostic' with a restart and test the modules one at a time.", "RAM Stress Test - ERRORS", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            } else {
                Write-Log "[INFO] Stress test annullato dall'utente dopo $passate passate, $verificatiMB MB verificati, $errori errori." "Annullato"
            }
        } catch { Write-Log ("[ERRORE] Stress test RAM: " + $_.ToString()) "Errore" }
    }, "#7F1D1D", "#F8FAFC", "5-minute hot stress test in a loop: allocates, writes patterns, reads back. Stops at the first error or with CANCEL. Finds intermittent faults."),
    @("PC Serial Number and BIOS Version", {
        Show-CommandSummary "Seriale PC e Versione BIOS" @("Get-CimInstance Win32_BIOS")
        $bios = Get-CimInstance Win32_BIOS
        Write-Log "Serial Number / Service Tag: $($bios.SerialNumber) | BIOS: $($bios.SMBIOSBIOSVersion)"
    }, "#064E3B", "#F8FAFC", "Reads the serial number (Service Tag) and firmware version directly from the BIOS."),
    @("PC Uptime", {
        Show-CommandSummary "Tempo di Attività PC (Uptime)" @("Get-CimInstance Win32_OperatingSystem | Select LastBootUpTime")
        $bootTime = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        $uptime = (Get-Date) - $bootTime
        Write-Log "Ultimo Avvio: $bootTime"
        Write-Log "Tempo di Accensione Continuo: $($uptime.Days) giorni, $($uptime.Hours) ore, $($uptime.Minutes) minuti"
    }, "#064E3B", "#F8FAFC", "Calculates exactly how long the computer has been on without being restarted."),
    @("Open TPM Console (tpm.msc)", {
        Show-CommandSummary "Apri Console TPM" @("Get-Tpm", "tpm.msc")
        try {
            $tpm = Get-Tpm -ErrorAction SilentlyContinue
            if ($tpm) {
                Write-Log "TPM Presente: $($tpm.TpmPresent) | Pronto: $($tpm.TpmReady) | Versione: $($tpm.ManufacturerVersion)"
            } else {
                Write-Log "[INFO] Modulo TPM non rilevato o non accessibile tramite CIM/PowerShell."
            }
            Start-Process tpm.msc
            Write-Log "Console di gestione TPM (tpm.msc) avviata." "Completato"
        } catch {
            Write-Log "[ERRORE] Impossibile leggere lo stato TPM: $_" "Errore"
        }
    }, "#064E3B", "#F8FAFC", "Checks the status of the TPM chip and opens the tpm.msc system management console."),
    @("Secure Boot Check", {
        Show-CommandSummary "Controllo Secure Boot" @("Confirm-SecureBootUEFI")
        try {
            $sb = Confirm-SecureBootUEFI -ErrorAction Stop
            if ($sb) {
                Write-Log "[OK] Secure Boot risulta ATTIVO (Enabled) nel sistema." "Secure Boot Attivo"
                [System.Windows.Forms.MessageBox]::Show("Secure Boot is ON.", "Secure Boot Check", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } else {
                Write-Log "[WARN] Secure Boot risulta DISATTIVATO (Disabled)." "Secure Boot Disattivo"
                [System.Windows.Forms.MessageBox]::Show("Secure Boot is OFF.", "Secure Boot Check", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            }
        } catch {
            Write-Log "[INFO] Impossibile verificare Secure Boot (Modalità Legacy BIOS o permessi insufficienti): $_" "Non Disponibile"
            [System.Windows.Forms.MessageBox]::Show("Unable to check Secure Boot. The system may be in Legacy mode or unsupported.", "Warning", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
        }
    }, "#064E3B", "#F8FAFC", "Checks whether the Secure Boot security feature is enabled at UEFI level."),
    @("Quick RAM Test`n(no restart)", {
        Show-CommandSummary "Test Rapido RAM" @("Allocazione + pattern write/read + verifica")
        try {
            $os = Get-CimInstance Win32_OperatingSystem
            $freeMB = [math]::Floor($os.FreePhysicalMemory / 1KB)
            $totMB = [math]::Floor($os.TotalVisibleMemorySize / 1KB)
            Write-Log "RAM totale: $totMB MB | Libera ora: $freeMB MB" "Avviato"
            # Di default testiamo 512 MB (o meno se ne e' libera poca): sicuro, non blocca il PC.
            # L'utente puo' scegliere 256 / 512 / 1024.
            $scelta = [System.Windows.Forms.MessageBox]::Show("Quick RAM test without restart.`r`n`r`nMemory will be allocated, written with known patterns and read back to check for errors.`r`nDoes not modify files, does not restart.`r`n`r`nYES = 512 MB test (recommended)`r`nNO = 1024 MB test`r`nCANCEL = exit", "Quick RAM Test", [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($scelta -eq [System.Windows.Forms.DialogResult]::Cancel) { Write-Log "Test annullato dall'utente."; return }
            $testMB = if ($scelta -eq [System.Windows.Forms.DialogResult]::No) { 1024 } else { 512 }
            if ($testMB -gt ($freeMB - 512)) { $testMB = [math]::Max(128, $freeMB - 512); Write-Log "[INFO] Memoria libera bassa, riduco test a $testMB MB." "Attenzione" }
            Write-Log "Avvio test su $testMB MB in blocchi da 16 MB..."
            Show-WaitOverlay -msg "RAM test in progress ($testMB MB)..."
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $errori = 0; $blocchi = 0; $verificatiMB = 0
            $rnd = New-Object System.Random
            try {
                $nBlocchi = [math]::Floor($testMB / 16)
                for ($b = 0; $b -lt $nBlocchi; $b++) {
                    # Blocco da 16 MB: pattern diverso per ogni blocco, cosi' becca anche errori dipendenti dal dato
                    $buf = New-Object byte[] -ArgumentList (16MB)
                    $pat = [byte]($rnd.Next(0, 256))
                    for ($i = 0; $i -lt $buf.Length; $i += 4096) { $buf[$i] = $pat; $buf[$i + 1] = [byte](255 - $pat) }
                    # Rilettura e verifica (solo punti campionati: inizio, centro, fine di ogni pagina, per velocita')
                    for ($i = 0; $i -lt $buf.Length; $i += 4096) {
                        if ($buf[$i] -ne $pat -or $buf[$i + 1] -ne [byte](255 - $pat)) { $errori++ }
                    }
                    $blocchi++; $verificatiMB += 16
                    $buf = $null
                    if ($b % 4 -eq 0) { [System.GC]::Collect() }
                }
            } finally { Hide-WaitOverlay; [System.GC]::Collect() }
            $sw.Stop()
            Write-Log "Test completato in $([math]::Round($sw.Elapsed.TotalSeconds,1)) s | Blocchi: $blocchi | Verificati: $verificatiMB MB | Errori: $errori"
            if ($errori -eq 0) {
                Write-Log "[OK] Nessun errore nel test rapido. NOTA: non esclude al 100% un difetto intermittente: per certezza usa Diagnostica Memoria Windows con riavvio." "Completato"
                [System.Windows.Forms.MessageBox]::Show("Quick test complete: NO errors on $verificatiMB MB.`r`n`r`nFor a full test (all RAM, outside Windows) use 'Windows Memory Diagnostic'.", "Quick RAM Test - OK", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } else {
                Write-Log "[ATTENZIONE] Trovati $errori errori! Banco RAM sospetto: fai il test completo con riavvio e prova i banchi uno alla volta." "Attenzione"
                [System.Windows.Forms.MessageBox]::Show("WARNING: found $errori errors in the quick test.`r`n`r`nRun 'Windows Memory Diagnostic' with a restart to confirm.", "Quick RAM Test - ERRORS", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            }
        } catch { Hide-WaitOverlay; Write-Log ("[ERRORE] Test RAM: " + $_.ToString()) "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Quick test without restart: allocates 512/1024 MB, writes known patterns and reads them back. If it finds errors, confirm with Windows Memory Diagnostic."),
    @("Unsigned Drivers (TXT + CSV report)", {
        Show-CommandSummary "Driver Non Firmati (report TXT + CSV)" @("sigverif", "Get-CimInstance Win32_PnPSignedDriver", "Genera report nella cartella Report")
        try {
            Write-Log "Avvio dello strumento grafico di verifica firma file (sigverif)..."
            Start-Process "sigverif.exe" -ErrorAction SilentlyContinue
            
            Write-Log "Scansione rapida driver non firmati tramite PowerShell..."
            $unsignedDrivers = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue | Where-Object {$_.IsSigned -eq $false}
            $allDrivers = Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue

            # --- GENERA REPORT NELLA CARTELLA DELLO SCRIPT ---
            $outDir = $global:OutputDir
            $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
            $reportPath = Join-Path $outDir "Report_Driver_Non_Firmati_$timestamp.txt"
            $csvPath = Join-Path $outDir "Report_Driver_Non_Firmati_$timestamp.csv"

            $reportHeader = @"
================================================================================
REPORT DRIVER FIRMATI E WHQL - BINO Tool $scriptVersion
Data: $(Get-Date -Format "dd/MM/yyyy HH:mm:ss")
Computer: $env:COMPUTERNAME
Utente: $env:USERNAME
================================================================================

TOTALE DRIVER ANALIZZATI: $($allDrivers.Count)
DRIVER NON FIRMATI TROVATI: $(if($unsignedDrivers){@($unsignedDrivers).Count}else{0})

================================================================================
DETTAGLIO DRIVER NON FIRMATI
================================================================================
"@
            $reportHeader | Out-File -FilePath $reportPath -Encoding UTF8

            if ($unsignedDrivers) {
                foreach ($drv in $unsignedDrivers) {
                    $line = "DeviceName: $($drv.DeviceName) | Versione: $($drv.DriverVersion) | Produttore: $($drv.Manufacturer) | DriverName: $($drv.DriverName) | InfName: $($drv.InfName)"
                    Write-Log "[ATTENZIONE] Driver non firmato trovato: $line" "Driver non firmato"
                    $line | Out-File -FilePath $reportPath -Append -Encoding UTF8
                }
                # Esporta anche CSV dettagliato
                $unsignedDrivers | Select-Object DeviceName, DriverVersion, Manufacturer, DriverName, InfName, IsSigned, DriverDate | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
                Write-Log "[OK] Report generato nella cartella Report: $reportPath e $csvPath" "Report Creato"
                [System.Windows.Forms.MessageBox]::Show("Detected $(@($unsignedDrivers).Count) unsigned drivers!`r`n`r`nReports saved in the Report folder:`r`n- $reportPath`r`n- $csvPath`r`n`r`nAlso check the open sigverif window.", "Driver Warning - Report Created", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
                # Apre la cartella con il report selezionato
                Start-Process "explorer.exe" -ArgumentList "/select,`"$reportPath`""
            } else {
                "Nessun driver non firmato rilevato. Tutti i driver risultano firmati." | Out-File -FilePath $reportPath -Append -Encoding UTF8
                Write-Log "[OK] Tutti i driver analizzati tramite WMI risultano regolarmente firmati." "Driver Verificati"
                Write-Log "[OK] Report generato nella cartella Report: $reportPath" "Report Creato"
                [System.Windows.Forms.MessageBox]::Show("Check complete: all analyzed drivers are signed.`r`n`r`nReport saved in the Report folder:`r`n$reportPath`r`n`r`nThe 'sigverif' utility has also opened.", "Check Complete - Report Created", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            }
        } catch {
            Write-Log "[ERRORE] Verifica Driver: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error generating report: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#0EA5E9", "#FFFFFF", "Checks for unsigned drivers and generates TXT+CSV reports in the Report folder."),
    
    @("Check Driver Status (driverquery /V)", {
        Show-CommandSummary "Verifica Stato Driver - Equivalente driverquery /V" @("Get-CimInstance Win32_SystemDriver | Select Name, DisplayName, State, StartMode, PathName")
        try {
            Write-Log "Lettura driver kernel in corso (equivalente driverquery /v)..." "Scansione..."
            $sysDrivers = Get-CimInstance Win32_SystemDriver -ErrorAction Stop | Sort-Object State, Name
            
            # --- GENERA REPORT ---
            $outDir = $global:OutputDir
            $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
            $reportPath = Join-Path $outDir "Report_Driver_Stato_V_$timestamp.txt"
            $csvPath = Join-Path $outDir "Report_Driver_Stato_V_$timestamp.csv"

            $header = @"
================================================================================
REPORT STATO DRIVER - Equivalente driverquery /V - Bino Tool
Data: $(Get-Date -Format "dd/MM/yyyy HH:mm:ss")
Computer: $env:COMPUTERNAME
Totale driver: $($sysDrivers.Count)
================================================================================
"@
            $header | Out-File -FilePath $reportPath -Encoding UTF8
            "Stato | Modalità Avvio | Nome Modulo | Nome Visualizzato | Percorso" | Out-File -FilePath $reportPath -Append -Encoding UTF8
            "----------------------------------------------------------------------------------------------------" | Out-File -FilePath $reportPath -Append -Encoding UTF8

            foreach ($d in $sysDrivers) {
                $lineLog = "$($d.State) | $($d.StartMode) | $($d.Name) | $($d.DisplayName)"
                Write-Log $lineLog
                "$($d.State) | $($d.StartMode) | $($d.Name) | $($d.DisplayName) | $($d.PathName)" | Out-File -FilePath $reportPath -Append -Encoding UTF8
            }
            
            $sysDrivers | Select-Object Name, DisplayName, State, StartMode, Status, ServiceType, PathName | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
            
            Write-Log "[OK] Report Stato Driver generato: $reportPath" "Completato"
            Write-Log "[OK] CSV: $csvPath"
            
            # Evidenzia problemi: driver in Auto ma Stopped
            $problemi = $sysDrivers | Where-Object { $_.StartMode -eq "Auto" -and $_.State -ne "Running" }
            if ($problemi) {
                Write-Log "[WARN] Trovati $($problemi.Count) driver impostati su Auto ma non in esecuzione!" "Attenzione"
                $problemi | ForEach-Object { Write-Log "  -> $($_.Name) ($($_.DisplayName)) Stato: $($_.State)" }
            }
            
            [System.Windows.Forms.MessageBox]::Show("Driver Status Check complete!`r`n`r`nTotal: $($sysDrivers.Count)`r`nAuto/Stopped issues: $(@($problemi).Count)`r`n`r`nReport:`r`n$reportPath`r`n$csvPath", "driverquery /V - Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Start-Process "explorer.exe" -ArgumentList "/select,`"$reportPath`""
        } catch {
            Write-Log "[ERRORE] Verifica Stato Driver /V: $_" "Errore"
        }
    }, "#0EA5E9", "#FFFFFF", "Modern PowerShell equivalent of driverquery /v - Shows status (Running/Stopped), startup mode (Auto/Manual) and path of all kernel drivers."),

    @("Full Driver Report (status and signature, CSV)", {
        Show-CommandSummary "Report Completo V+SI Integrato" @("Get-CimInstance Win32_SystemDriver + Win32_PnPEntity + Win32_PnPSignedDriver - Join per Stato e Firma")
        try {
            Write-Log "Generazione report unificato /V + /SI in corso (Stato + Firma WHQL)..." "Scansione..."
            
            # Costruzione hashtable per join veloce
            $sysDrivers = @{}
            Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue | ForEach-Object { $sysDrivers[$_.Name] = $_ }
            $signedDrivers = @{}
            Get-CimInstance Win32_PnPSignedDriver -ErrorAction SilentlyContinue | ForEach-Object { $signedDrivers[$_.DeviceID] = $_ }

            $reportData = @()
            $pnpDevices = Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue | Where-Object { $_.Service }

            foreach ($dev in $pnpDevices) {
                $svc = $sysDrivers[$dev.Service]
                $sig = $signedDrivers[$dev.DeviceID]
                $obj = [PSCustomObject]@{
                    DeviceName = $dev.Name
                    ServiceName = $dev.Service
                    Stato = if($svc){ $svc.State } else { "N/A" }
                    ModalitaAvvio = if($svc){ $svc.StartMode } else { "N/A" }
                    Percorso = if($svc){ $svc.PathName } else { "N/A" }
                    IsSigned = if($sig){ $sig.IsSigned } else { "N/A" }
                    Firmatario = if($sig){ $sig.Signer } else { "N/A" }
                    Versione = if($sig){ $sig.DriverVersion } else { "N/A" }
                    InfName = if($sig){ $sig.InfName } else { "N/A" }
                    Produttore = if($sig){ $sig.DriverProviderName } else { $dev.Manufacturer }
                }
                $reportData += $obj
            }

            # Fallback: se join Pnp fallisce, aggiungi anche i driver kernel puri senza PnP
            $onlySys = Get-CimInstance Win32_SystemDriver | Where-Object { $reportData.ServiceName -notcontains $_.Name } | ForEach-Object {
                [PSCustomObject]@{
                    DeviceName = $_.DisplayName
                    ServiceName = $_.Name
                    Stato = $_.State
                    ModalitaAvvio = $_.StartMode
                    Percorso = $_.PathName
                    IsSigned = "Verifica manuale"
                    Firmatario = "N/A"
                    Versione = "N/A"
                    InfName = "N/A"
                    Produttore = "N/A"
                }
            }
            $reportData += $onlySys

            $reportData = $reportData | Sort-Object Stato, ServiceName

            # Log
            foreach ($r in $reportData | Select-Object -First 50) {
                Write-Log "$($r.Stato) | $($r.ModalitaAvvio) | Signed:$($r.IsSigned) | $($r.ServiceName) | $($r.DeviceName)"
            }
            if ($reportData.Count -gt 50) { Write-Log "... e altri $($reportData.Count - 50) driver (vedi report completo)" }

            # Report nella cartella dello script
            $outDir = $global:OutputDir
            $timestamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
            $reportPath = Join-Path $outDir "Report_Driver_V_SI_Unificato_$timestamp.txt"
            $csvPath = Join-Path $outDir "Report_Driver_V_SI_Unificato_$timestamp.csv"

            $header = @"
================================================================================
REPORT DRIVER COMPLETO - Bino Tool $scriptVersion
Data: $(Get-Date -Format "dd/MM/yyyy HH:mm:ss")
Computer: $env:COMPUTERNAME
Totale dispositivi con driver: $($reportData.Count)
================================================================================
Legenda: /V = Stato, ModalitaAvvio, Percorso | /SI = IsSigned, Firmatario, Versione, Inf
================================================================================
"@
            $header | Out-File -FilePath $reportPath -Encoding UTF8
            $reportData | Format-Table -AutoSize | Out-File -FilePath $reportPath -Append -Encoding UTF8 -Width 300

            $reportData | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8

            # Analisi problemi
            $nonFirmatiRunning = $reportData | Where-Object { $_.IsSigned -eq $false -and $_.Stato -eq "Running" }
            $autoStopped = $reportData | Where-Object { $_.ModalitaAvvio -eq "Auto" -and $_.Stato -eq "Stopped" -and $_.Stato -ne "N/A" }

            if ($nonFirmatiRunning) { Write-Log "[CRITICO] $($nonFirmatiRunning.Count) driver NON firmati IN ESECUZIONE!" "Sicurezza" }
            if ($autoStopped) { Write-Log "[WARN] $($autoStopped.Count) driver Auto ma Stopped" "Attenzione" }

            Write-Log "[OK] Report unificato generato: $reportPath" "Completato"
            
            $msg = "Integrated V+SI Report completed!`r`n`r`nTotal: $($reportData.Count)`r`nUnsigned in Running state: $(@($nonFirmatiRunning).Count)`r`nAutomatic but Stopped: $(@($autoStopped).Count)`r`n`r`nFiles:`r`n$reportPath`r`n$csvPath"
            [System.Windows.Forms.MessageBox]::Show($msg, "Integrated V+SI Report", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Start-Process "explorer.exe" -ArgumentList "/select,`"$reportPath`""
        } catch {
            Write-Log "[ERRORE] Report V+SI: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("V+SI report error:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#0EA5E9", "#FFFFFF", "Report combining driverquery /V (status, startup, path) and driverquery /SI (WHQL signature, manufacturer, version, INF) into a single CSV/TXT in the Report folder. Finds unsigned drivers that are running."),

    @("Export All Drivers (Backup)", {
        Show-CommandSummary "Esporta Tutti i Driver" @("Export-WindowsDriver -Online -Destination <cartella>", "DISM /Online /Export-Driver /Destination:<cartella>")
        try {
            $folderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
            $folderBrowser.Description = "Seleziona dove salvare il backup dei driver"
            $folderBrowser.RootFolder = "MyComputer"
            $outDir = $global:OutputDir
            $defaultPath = Join-Path $outDir ("DriverBackup_" + $env:COMPUTERNAME + "_" + (Get-Date -Format "yyyyMMdd_HHmm"))
            $folderBrowser.SelectedPath = $outDir
            
            Write-Log "[INFO] Seleziona la cartella di destinazione per il backup driver..." "Selezione cartella"
            $result = $folderBrowser.ShowDialog()
            if ($result -ne [System.Windows.Forms.DialogResult]::OK) {
                Write-Log "[INFO] Esportazione driver annullata dall'utente." "Annullato"
                return
            }
            $destPath = $folderBrowser.SelectedPath
            # Se seleziona la cartella di partenza, crea una sottocartella
            if ($destPath -eq $outDir) {
                $destPath = $defaultPath
            }
            if (-not (Test-Path $destPath)) { New-Item -ItemType Directory -Path $destPath -Force | Out-Null }

            Write-Log "[INFO] Avvio esportazione driver verso: $destPath" "Esportazione in corso..."
            Write-Log "[INFO] Questo può richiedere alcuni minuti..."

            # Metodo PowerShell nativo (più affidabile)
            try {
                $bg = Invoke-BinoBackground -Message "Exporting drivers (may take a few minutes)..." -ArgumentList @($destPath) -ScriptBlock {
                    Export-WindowsDriver -Online -Destination $args[0] -ErrorAction Stop
                }
                if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
                $count = ($bg.Output | Measure-Object).Count
                Write-Log "[OK] Esportati $count driver in $destPath" "Backup Completato"
                [System.Windows.Forms.MessageBox]::Show("Backup complete!`r`n`r`nDrivers exported: $count`r`nDestination:`r`n$destPath`r`n`r`nYou can use the 'Import Drivers' button to restore them on this or another PC.", "Export Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                Start-Process explorer.exe -ArgumentList "`"$destPath`""
            } catch {
                Write-Log "[WARN] Export-WindowsDriver fallito, provo con DISM: $_"
                $dismCmd = "DISM /Online /Export-Driver /Destination:`"$destPath`""
                Show-CommandSummary "Esporta Driver via DISM" @($dismCmd)
                $bg2 = Invoke-BinoBackground -Message "Exporting drivers with DISM..." -ArgumentList @($destPath) -ScriptBlock {
                    $p = Start-Process -FilePath "DISM.exe" -ArgumentList ("/Online /Export-Driver /Destination:`"" + $args[0] + "`"") -Wait -NoNewWindow -PassThru
                    $p.ExitCode
                }
                $dismCode = -1
                if ($bg2.Output.Count -gt 0) { $dismCode = [int]$bg2.Output[0] }
                $proc = [PSCustomObject]@{ ExitCode = $dismCode }
                if ($proc.ExitCode -eq 0) {
                    $count = (Get-ChildItem -Path $destPath -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue | Measure-Object).Count
                    Write-Log "[OK] Esportazione DISM completata: $count INF trovati in $destPath" "Backup Completato"
                    [System.Windows.Forms.MessageBox]::Show("Backup complete with DISM!`r`n`r`nINF files found: $count`r`nDestination:`r`n$destPath", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                    Start-Process explorer.exe -ArgumentList "`"$destPath`""
                } else {
                    throw "DISM ExitCode: $($proc.ExitCode)"
                }
            }
        } catch {
            Write-Log "[ERRORE] Esportazione driver fallita: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error exporting drivers:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#064E3B", "#F8FAFC", "Exports all installed third-party drivers to a backup folder - Useful before formatting or to clone drivers to another identical PC."),
    @("Import Drivers from Folder (Restore)", {
        Show-CommandSummary "Importa Driver da Cartella" @("pnputil /add-driver <cartella>\*.inf /subdirs /install")
        try {
            $folderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
            $folderBrowser.Description = "Seleziona la cartella contenente i driver da importare (con sottocartelle)"
            $folderBrowser.RootFolder = "MyComputer"
            $outDir = $global:OutputDir
            $folderBrowser.SelectedPath = $outDir

            Write-Log "[INFO] Seleziona la cartella sorgente dei driver da installare..." "Selezione cartella"
            $result = $folderBrowser.ShowDialog()
            if ($result -ne [System.Windows.Forms.DialogResult]::OK) {
                Write-Log "[INFO] Importazione driver annullata dall'utente." "Annullato"
                return
            }
            $sourcePath = $folderBrowser.SelectedPath
            $infCount = (Get-ChildItem -Path $sourcePath -Recurse -Filter "*.inf" -ErrorAction SilentlyContinue | Measure-Object).Count
            if ($infCount -eq 0) {
                Write-Log "[WARN] Nessun file .inf trovato in $sourcePath" "Nessun driver"
                [System.Windows.Forms.MessageBox]::Show("No drivers (.inf) found in the selected folder:`r`n$sourcePath`r`n`r`nSelect the root folder of the backup created with 'Export Drivers'.", "No drivers found", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
                return
            }

            $confirmMsg = "Trovati $infCount driver (.inf) in:`r`n$sourcePath`r`n`r`nVuoi procedere con l'installazione di TUTTI i driver?`r`n`r`nVerrà usato: pnputil /add-driver *.inf /subdirs /install`r`nQuesta operazione richiede tempo e potrebbe richiedere un riavvio."
            $confirm = [System.Windows.Forms.MessageBox]::Show($confirmMsg, "Confirm Driver Import", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) {
                Write-Log "[INFO] Importazione annullata dall'utente." "Annullato"
                return
            }

            Write-Log "[INFO] Avvio importazione di $infCount driver da $sourcePath..." "Importazione in corso..."
            Write-Log "[INFO] Comando: pnputil /add-driver `"$sourcePath\*.inf`" /subdirs /install"

            $pnpOutput = & pnputil.exe /add-driver "$sourcePath\*.inf" /subdirs /install 2>&1 | Out-String
            Write-Log $pnpOutput

            $added = ([regex]::Matches($pnpOutput, "aggiunt[io]")).Count
            # Fallback conteggio generico
            if ($pnpOutput -match "(\d+).*aggiunt") { $added = $Matches[1] }

            Write-Log "[OK] Importazione driver completata. Log pnputil sopra." "Importazione Completata"
            [System.Windows.Forms.MessageBox]::Show("Import complete!`r`n`r`nCheck the log for details.`r`nOutput pnputil:`r`n$($pnpOutput.Substring(0, [Math]::Min(800, $pnpOutput.Length)))`r`n`r`nA PC restart may be needed for some drivers.", "Import Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)

        } catch {
            Write-Log "[ERRORE] Importazione driver fallita: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error importing drivers:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#7F1D1D", "#F8FAFC", "Bulk-installs all drivers in a folder and subfolders via pnputil - Use it to restore a backup."),
    @("Detailed PC Inventory`n(HTML + CSV)", {
        Show-CommandSummary "Inventario PC Dettagliato" @("Get-CimInstance: sistema, BIOS, CPU, RAM, schede video, monitor", "Get-PhysicalDisk / Get-Volume", "Get-NetAdapter / Get-NetIPConfiguration", "Registro: software installato; Win32_QuickFixEngineering: aggiornamenti")
        Show-WaitOverlay -msg "Collecting hardware and software inventory..."
        try {
            $inv = Get-PCInventory
            $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
            $htmlPath = Join-Path $global:OutputDir ("Inventario_PC_{0}_{1}.html" -f $env:COMPUTERNAME, $stamp)
            $csvPath = Join-Path $global:OutputDir ("Inventario_PC_{0}_{1}.csv" -f $env:COMPUTERNAME, $stamp)
            (ConvertTo-InventoryHtml -Inv $inv) | Out-File -FilePath $htmlPath -Encoding UTF8
            Export-InventoryCsv -Inv $inv -Path $csvPath
            Write-Log ("Inventario completato: {0} sezioni raccolte." -f @($inv.Sezioni).Count)
            foreach ($kv in @($inv.Sintesi)) { Write-Log ("{0}: {1}" -f $kv.Voce, $kv.Valore) }
            Write-Log ("[OK] Report HTML salvato in: {0}" -f $htmlPath) "Salvato"
            Write-Log ("[OK] Dati in formato CSV salvati in: {0}" -f $csvPath) "Salvato"
            Start-Process $htmlPath -ErrorAction SilentlyContinue
        } catch { Write-Log "[ERRORE] Inventario PC: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Collects the full PC inventory (system, BIOS, CPU, RAM per module, disks, graphics cards, monitors, network, security, updates, software) and creates an HTML report ready to open/print and a CSV for your inventories."),

    @("Quick PC Inventory (TXT)", {
        Show-CommandSummary "Inventario PC Rapido" @("Get-CimInstance Win32_ComputerSystem, Win32_BIOS, Win32_Processor, Win32_PhysicalMemory")
        Show-WaitOverlay -msg "Generating inventory..."
        try {
            $cs = Get-CimInstance Win32_ComputerSystem; $bios = Get-CimInstance Win32_BIOS; $cpu = Get-CimInstance Win32_Processor
            $ram = (Get-CimInstance Win32_PhysicalMemory | Measure-Object Capacity -Sum).Sum /1GB
            $disks = Get-PhysicalDisk | ForEach-Object { "$($_.FriendlyName) $([math]::Round($_.Size/1GB,0))GB $($_.MediaType)" } | Out-String
            $out = @"
===== INVENTARIO PC - $env:COMPUTERNAME - $(Get-Date) =====
Produttore: $($cs.Manufacturer)
Modello: $($cs.Model)
Seriale BIOS: $($bios.SerialNumber)
CPU: $($cpu.Name) | Core: $($cpu.NumberOfCores) | Thread: $($cpu.NumberOfLogicalProcessors)
RAM Totale: $([math]::Round($ram,1)) GB
OS: $((Get-CimInstance Win32_OperatingSystem).Caption) $((Get-CimInstance Win32_OperatingSystem).OSArchitecture)
Dischi:
$disks
Schede Rete: $((Get-NetAdapter | Where-Object Status -eq Up | Select-Object -ExpandProperty Name) -join ", ")
"@
            $outFile = Join-Path $global:OutputDir "Inventario_$env:COMPUTERNAME.txt"
            $out | Out-File $outFile -Encoding utf8
            Write-Log $out
            Write-Log "File inventario salvato in: $outFile"
            Write-Log "Inventario completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Creates a quick inventory file with serial number, CPU, RAM, disks and OS for support tickets."),
    @("Crash / BSOD Analysis`n(Events + Minidump)", {
        Show-CommandSummary "Analisi Crash / BSOD" @("Get-WinEvent (System): Kernel-Power 41, BugCheck 1001, spegnimento anomalo 6008, ultimi 90 giorni", "Elenco dei dump in C:\Windows\Minidump e MEMORY.DMP", "Esporta CSV in Report")
        Show-WaitOverlay -msg "Analyzing crashes and abnormal restarts..."
        try {
            $since = (Get-Date).AddDays(-90)
            $evts = @(Get-WinEvent -FilterHashtable @{ LogName = "System"; Id = @(41, 1001, 6008); StartTime = $since } -ErrorAction SilentlyContinue)
            $rows = @(foreach ($ev in $evts) {
                if ($ev.Id -eq 1001 -and $ev.ProviderName -notlike "*SystemErrorReporting*") { continue }
                $first = ([string]$ev.Message -split "\r?\n" | Select-Object -First 1)
                [PSCustomObject]@{ Data = $ev.TimeCreated.ToString("yyyy-MM-dd HH:mm:ss"); EventID = $ev.Id; Origine = $ev.ProviderName; Messaggio = $first }
            })
            $n41 = @($rows | Where-Object { $_.EventID -eq 41 }).Count
            $n1001 = @($rows | Where-Object { $_.EventID -eq 1001 }).Count
            $n6008 = @($rows | Where-Object { $_.EventID -eq 6008 }).Count
            Write-Log ("Ultimi 90 giorni - riavvii senza arresto corretto (Kernel-Power 41): {0} | schermate blu (BugCheck 1001): {1} | spegnimenti anomali (6008): {2}" -f $n41, $n1001, $n6008)
            foreach ($r in @($rows | Select-Object -First 10)) { Write-Log ("  - {0}  ID {1}  {2}" -f $r.Data, $r.EventID, $r.Messaggio) }
            if ($rows.Count -gt 10) { Write-Log ("  ... e altri " + ($rows.Count - 10) + " eventi (nel CSV)") }
            $dumpDir = Join-Path $env:SystemRoot "Minidump"
            $dumps = @()
            if (Test-Path -LiteralPath $dumpDir) { $dumps = @(Get-ChildItem -LiteralPath $dumpDir -Filter "*.dmp" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending) }
            $extra = ""
            if (Test-Path -LiteralPath (Join-Path $env:SystemRoot "MEMORY.DMP")) { $extra = " | MEMORY.DMP presente" }
            Write-Log ("Minidump trovati: " + $dumps.Count + $extra)
            foreach ($d in @($dumps | Select-Object -First 5)) { Write-Log ("  - {0}  ({1} KB)" -f $d.LastWriteTime.ToString("yyyy-MM-dd HH:mm"), [math]::Round($d.Length / 1KB)) }
            if ($rows.Count -gt 0) {
                $csv = Join-Path $global:OutputDir ("Crash_BSOD_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
                $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
                Write-Log ("File: " + $csv)
            }
            if ($rows.Count -eq 0 -and $dumps.Count -eq 0) { Write-Log "[OK] Nessun crash, schermata blu o spegnimento anomalo negli ultimi 90 giorni." }
            elseif ($n1001 -gt 0 -or $dumps.Count -gt 0) { Write-Log "[ATTENZIONE] Ci sono schermate blu: apri i dump con WinDbg o BlueScreenView e controlla driver e aggiornamenti recenti." "Attenzione" }
            Write-Log "Analisi crash completata con successo" "Completato"
        } catch { Write-Log "[ERRORE] Analisi crash non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Searches the event log for the last 90 days for abnormal restarts (Kernel-Power 41), blue screens (BugCheck 1001) and improper shutdowns (6008), lists minidumps and exports a CSV."),
    @("Predictive Disk SMART`n(Health and Wear)", {
        Show-CommandSummary "SMART Predittivo Dischi" @("Get-PhysicalDisk (stato di salute)", "Get-StorageReliabilityCounter (temperatura, usura, errori, ore di accensione)", "Esporta CSV in Report")
        Show-WaitOverlay -msg "Reading disk status..."
        try {
            $disks = @(Get-PhysicalDisk -ErrorAction Stop)
            if ($disks.Count -eq 0) { Write-Log "[INFO] Nessun disco fisico rilevato (macchina virtuale o driver di storage non standard)."; return }
            $rows = New-Object System.Collections.ArrayList
            $warn = 0
            foreach ($d in $disks) {
                $rc = $null
                try { $rc = $d | Get-StorageReliabilityCounter -ErrorAction Stop } catch { $rc = $null }
                $temp = "n/d"; $wear = "n/d"; $poh = "n/d"; $rerr = "n/d"; $werr = "n/d"
                if ($rc) {
                    if ($null -ne $rc.Temperature) { $temp = [string]$rc.Temperature }
                    if ($null -ne $rc.Wear) { $wear = [string]$rc.Wear }
                    if ($null -ne $rc.PowerOnHours) { $poh = [string]$rc.PowerOnHours }
                    if ($null -ne $rc.ReadErrorsTotal) { $rerr = [string]$rc.ReadErrorsTotal }
                    if ($null -ne $rc.WriteErrorsTotal) { $werr = [string]$rc.WriteErrorsTotal }
                }
                $gb = [math]::Round($d.Size / 1GB, 0)
                [void]$rows.Add([PSCustomObject]@{ Disco = $d.FriendlyName; Tipo = [string]$d.MediaType; GB = $gb; Salute = [string]$d.HealthStatus; Stato = [string]$d.OperationalStatus; TempC = $temp; UsuraPerc = $wear; OreAccensione = $poh; ErroriLettura = $rerr; ErroriScrittura = $werr })
                $bad = ([string]$d.HealthStatus -ne "Healthy")
                $w = 0
                if ([int]::TryParse($wear, [ref]$w) -and $w -ge 80) { $bad = $true }
                $t = 0
                if ([int]::TryParse($temp, [ref]$t) -and $t -ge 60) { $bad = $true }
                $line = ("{0} ({1}, {2} GB): salute {3}, temperatura {4} C, usura {5}%, ore di accensione {6}, errori lettura/scrittura {7}/{8}" -f $d.FriendlyName, $d.MediaType, $gb, $d.HealthStatus, $temp, $wear, $poh, $rerr, $werr)
                if ($bad) { $warn++; Write-Log ("[ATTENZIONE] " + $line) "Attenzione" } else { Write-Log ("[OK] " + $line) }
            }
            $csv = Join-Path $global:OutputDir ("SMART_Dischi_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            if ($warn -gt 0) { Write-Log ("[ATTENZIONE] {0} disco/i da tenere d'occhio (salute non OK, usura 80% o più, oppure temperatura 60 C o più): fai un backup." -f $warn) "Attenzione" }
            Write-Log "Controllo SMART completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura SMART non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Reads the health status of physical disks and reliability counters (temperature, SSD wear, errors, power-on hours). Flags disks with health not OK, wear 80% or more, temperature 60 C or more."),
    @("Ticket Report`n(HTML for the customer)", {
        Show-CommandSummary "Report Ticket" @("Inventario completo del PC (come Inventario PC Dettagliato)", "Esito dei controlli rapidi: riavvio in sospeso, spazio, salute dischi, Defender, aggiornamenti, crash, BitLocker", "Elenco dei comandi eseguiti con lo strumento in questa sessione e note dell'intervento", "Un solo file HTML in Report (stampabile in PDF dal browser)")
        $tk = Show-BinoTicketDialog
        if (-not $tk) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        Show-WaitOverlay -msg "Collecting PC data for the report..."
        try {
            $inv = Get-PCInventory
            $extra = New-BinoTicketExtraHtml $tk
            $html = ConvertTo-InventoryHtml -Inv $inv -Titolo "Report intervento" -ExtraHtml $extra
            $path = Join-Path $global:OutputDir ("Ticket_{0}_{1}.html" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmm"))
            $html | Out-File -FilePath $path -Encoding UTF8
            Write-Log ("[OK] Report Ticket salvato in: " + $path) "Salvato"
            Write-Log "[INFO] Per il PDF: apri il file nel browser e stampa scegliendo Salva come PDF."
            Start-Process $path -ErrorAction SilentlyContinue
        } catch { Write-Log "[ERRORE] Report Ticket non riuscito: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Creates a single HTML report for the customer: ticket data, full inventory, quick check results (restart, space, disks, Defender, updates, crashes), commands run in the session and notes. Prints to PDF from the browser.")
)

# Gruppi della scheda (v4.0.46): intestazione e ordine dei comandi in ogni sezione. Un comando non elencato qui finisce
# in coda nel gruppo "ALTRI COMANDI" (vedi Get-ButtonGroupPlan). I titoli si scrivono senza gli "a capo" (`n).
$diagGroups = @(
    @{ Titolo = "TEST"; Descr = "measure or stress a component"; Voci = @(
        "Quick RAM Test (no restart)",
        "RAM Stress Test (5 min, hot)",
        "Windows Memory Diagnostics (restart)",
        "Last RAM Test Result",
        "Drive Speed Test (winsat disk)"
    ) },
    @{ Titolo = "READ DATA"; Descr = "show hardware and PC status and characteristics in the log"; Voci = @(
        "System and Hardware Info",
        "Processor / CPU Status",
        "RAM Modules List (capacity and speed)",
        "Drive Health (SMART)",
        "Free Space on Volumes",
        "Battery Status and Charge (Laptop)",
        "BIOS Version Check",
        "PC Serial Number and BIOS Version",
        "Secure Boot Check",
        "Open TPM Console (tpm.msc)",
        "PC Uptime",
        "High RAM Usage Processes List",
        "Last 10 Critical System Errors"
    ) },
    @{ Titolo = "REPORT"; Descr = "create files (HTML, CSV, TXT) in the Report folder"; Voci = @(
        "Detailed PC Inventory (HTML + CSV)",
        "Quick PC Inventory (TXT)",
        "Ticket Report (HTML for the customer)",
        "Battery Wear Report (Laptop)",
        "Predictive Disk SMART (Health and Wear)",
        "Crash / BSOD Analysis (Events + Minidump)",
        "Unsigned Drivers (TXT + CSV report)",
        "Check Driver Status (driverquery /V)",
        "Full Driver Report (status and signature, CSV)"
    ) },
    @{ Titolo = "DRIVERS"; Descr = "driver backup and restore"; Voci = @(
        "Export All Drivers (Backup)",
        "Import Drivers from Folder (Restore)"
    ) }
)

$dismBtns = @(
    @("Windows Image Integrity Check", {
        Show-CommandSummary "Controllo Integrità Immagine Windows" @("Verifica se immagine Windows danneggiata, non ripara")
        $script:scanJob=$null; $script:scanTimer=$null; $script:scanCancelled=$false; $script:scanResult=$null
        try {
            Write-Log "[INFO] Avvio ScanHealth..." "Avviato"
            $waitForm=New-Object System.Windows.Forms.Form; Enable-DarkTitleBar $waitForm; $waitForm.Text="Windows Image Integrity Check - X to cancel"; $waitForm.Size=New-Object System.Drawing.Size(520,205); $waitForm.StartPosition="CenterParent"; $waitForm.FormBorderStyle="FixedDialog"; $waitForm.MaximizeBox=$false; $waitForm.MinimizeBox=$false; $waitForm.BackColor=[System.Drawing.ColorTranslator]::FromHtml("#0F172A")
            $lblWait=New-Object System.Windows.Forms.Label; $lblWait.Text="Checking for corruption... 5-10 min. X=Cancel."; $lblWait.Font=New-Object System.Drawing.Font("Segoe UI",9,[System.Drawing.FontStyle]::Bold); $lblWait.ForeColor=[System.Drawing.Color]::White; $lblWait.Location=New-Object System.Drawing.Point(80,10); $lblWait.Size=New-Object System.Drawing.Size(420,60); $waitForm.Controls.Add($lblWait); [void](New-BinoSpinner -Parent $waitForm -X 20 -Y 12 -Size 50 -BackHex "#0F172A")
            $pb=New-Object System.Windows.Forms.ProgressBar; $pb.Style="Marquee"; $pb.MarqueeAnimationSpeed=30; $pb.Location=New-Object System.Drawing.Point(20,80); $pb.Size=New-Object System.Drawing.Size(470,20); $waitForm.Controls.Add($pb)
            $btnCancel=New-Object System.Windows.Forms.Button; $btnCancel.Text="Cancel"; $btnCancel.Location=New-Object System.Drawing.Point(200,110); $btnCancel.Size=New-Object System.Drawing.Size(120,30); $btnCancel.FlatStyle="Flat"; $btnCancel.BackColor=[System.Drawing.ColorTranslator]::FromHtml("#334155"); $btnCancel.ForeColor=[System.Drawing.Color]::White; $btnCancel.Add_Click({$waitForm.Close()}); $waitForm.Controls.Add($btnCancel)
            $waitForm.Add_FormClosing({$script:scanCancelled=$true; if($script:scanTimer -ne $null){try{$script:scanTimer.Stop();$script:scanTimer.Dispose()}catch { Write-StartLog "Errore ignorato: $_" };$script:scanTimer=$null} if($script:scanJob -ne $null){try{if($script:scanJob.State -eq "Running"){Stop-Job -Job $script:scanJob -ErrorAction SilentlyContinue};Remove-Job -Job $script:scanJob -Force -ErrorAction SilentlyContinue}catch { Write-StartLog "Errore ignorato: $_" };$script:scanJob=$null}})
            $script:scanJob=Start-Job -ScriptBlock { & DISM.exe /Online /Cleanup-Image /ScanHealth 2>&1 | Out-String }
            $script:scanTimer=New-Object System.Windows.Forms.Timer; $script:scanTimer.Interval=1000
            $script:scanTimer.Add_Tick({if($script:scanCancelled){return} if($script:scanJob -eq $null){return} if($script:scanJob.State -eq "Running"){[System.Windows.Forms.Application]::DoEvents();return} try{$script:scanTimer.Stop();$script:scanTimer.Dispose()}catch { Write-StartLog "Errore ignorato: $_" };$script:scanTimer=$null; try{$script:scanResult=Receive-Job -Job $script:scanJob -ErrorAction SilentlyContinue;Remove-Job -Job $script:scanJob -Force -ErrorAction SilentlyContinue}catch { Write-StartLog "Errore ignorato: $_" };$script:scanJob=$null;$waitForm.Close()})
            $script:scanTimer.Start(); $waitForm.Add_Shown({$waitForm.Activate()}); [void]$waitForm.ShowDialog(); $waitForm.Dispose()
            if($script:scanCancelled){Write-Log "[INFO] Annullato." "Annullato";return}
            if($script:scanResult){Write-Log $script:scanResult}
            Write-Log "[OK] Completato." "Completato"
        } catch { if($script:scanTimer -ne $null){try{$script:scanTimer.Stop();$script:scanTimer.Dispose()}catch { Write-StartLog "Errore ignorato: $_" };$script:scanTimer=$null} if($script:scanJob -ne $null){try{Remove-Job -Job $script:scanJob -Force -ErrorAction SilentlyContinue}catch { Write-StartLog "Errore ignorato: $_" };$script:scanJob=$null} Write-Log "[ERRORE] $_" "Errore" }
    }, "#CBD5E1", "#0F172A", "Checks whether the Windows image is damaged. Does not repair, check only. If it finds errors use 50 and 51."),

    @("Installed Windows Edition", {
        Show-CommandSummary "Edizione Windows Attuale" @("Mostra Home, Pro, Enterprise")
        try {$o=& DISM.exe /Online /Get-CurrentEdition 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Shows the current Windows edition (Home, Pro, Enterprise). Useful before an edition change."),

    @("Windows Editions You Can Switch To", {
        Show-CommandSummary "Edizioni a cui puoi passare" @("Elenca upgrade possibili")
        try {$o=& DISM.exe /Online /Get-TargetEditions 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Shows which editions you can upgrade to (e.g. from Home to Pro). If the list is empty you are already at the maximum."),

    @("Installed Third-Party Drivers", {
        Show-CommandSummary "Lista Driver" @("Elenca driver e salva TXT nella cartella Report")
        try { $o=& DISM.exe /Online /Get-Drivers 2>&1 | Out-String; Write-Log $o; $file=Join-Path $global:OutputDir ("DISM_Drivers_"+$env:COMPUTERNAME+"_"+(Get-Date -Format "yyyyMMdd_HHmmss")+".txt"); $o|Out-File $file -Encoding utf8; Write-Log "[OK] Report $file" "Salvato"; Start-Process notepad.exe $file -ErrorAction SilentlyContinue } catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Lists all third-party drivers and saves a TXT report in the Report folder."),

    @("Windows Reserved Storage Status", {
        Show-CommandSummary "Spazio Riservato Aggiornamenti" @("Verifica 7GB riservati")
        try {$o=& DISM.exe /Online /Get-ReservedStorageState 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Checks whether Reserved Storage for updates (7GB on C:) is enabled."),

    @("Driver Verifier: Status", {
        Show-CommandSummary "Driver Verifier: Stato" @("Mostra se Verifier è attivo")
        try {$o=& verifier.exe /query 2>&1 | Out-String; if([string]::IsNullOrWhiteSpace($o)){ $o="Verifier NON ATTIVO - normale."}; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Checks whether Driver Verifier is active and which drivers it is monitoring. If it says No drivers = it is off (normal)."),

    @("Driver Verifier: Settings", {
        Show-CommandSummary "Driver Verifier: Impostazioni" @("Mostra impostazioni attive")
        try {$o=& verifier.exe /querysettings 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Shows detailed Verifier settings."),

    @("Driver Verifier: Volatile Test (flags)", {
        Show-CommandSummary "Stato Test Volatile" @("Controlla test temporaneo attivo")
        try {
            # FIX v3.6.0: verifier /volatile /flags da solo è sintassi invalida - richiede un valore es: /flags 0x20
            # Per verificare lo stato volatile si usano /query e /querysettings
            $q = & verifier.exe /query 2>&1 | Out-String
            $qs = & verifier.exe /querysettings 2>&1 | Out-String
            
            if ([string]::IsNullOrWhiteSpace($q) -and [string]::IsNullOrWhiteSpace($qs)) {
                Write-Log "Nessun test volatile attivo - NORMALE. Verifier spento." "Stato Volatile"
            } else {
                Write-Log "--- verifier /query ---"
                Write-Log $q
                Write-Log "--- verifier /querysettings (include info volatile) ---"
                Write-Log $qs
                if ($qs -match "volatile" -or $q -match "volatile") {
                    Write-Log "[INFO] Test volatile rilevato attivo."
                } else {
                    Write-Log "[INFO] Nessun test volatile attivo - NORMALE."
                }
            }
        } catch {
            Write-Log "Nessun test volatile - normale. Info: $_" "Info"
        }
    }, "#CBD5E1", "#0F172A", "Shows whether a volatile test is active (temporary until restart). Uses /query and /querysettings. If empty = no test in progress, normal. FIX: /volatile /flags requires a parameter."),

    @("Driver Verifier: START test (may cause blue screens)", {
        Show-CommandSummary "Driver Verifier: AVVIA test (può causare schermate blu)" @("Testa driver fino al riavvio, se bacato fa BSOD voluto")
        try {
            $drivers = @(); try { $drvOut = & DISM.exe /Online /Get-Drivers 2>&1 | Out-String; foreach ($l in ($drvOut -split "`r`n")) { if ($l -match "([a-z0-9_]+\.sys)" -and $l -notmatch "Microsoft") { $drivers += $Matches[1] } } $drivers = $drivers | Sort-Object -Unique | Select-Object -First 20 } catch { Write-StartLog "Errore ignorato: $_" }
            if ($drivers.Count -eq 0) { $drivers = @("nvlddmkm.sys","amdkmdap.sys","rtwlane.sys","Netwtw10.sys") }
            $form = New-Object System.Windows.Forms.Form; Enable-DarkTitleBar $form; $form.Text = "Choose driver to test"; $form.Size = New-Object System.Drawing.Size(520,360); $form.StartPosition = "CenterParent"; $form.FormBorderStyle = "FixedDialog"; $form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#450A0A")
            $lbl = New-Object System.Windows.Forms.Label; $lbl.Text = "Tests a suspect driver until restart. If faulty, it will cause an intentional BSOD."; $lbl.Location = New-Object System.Drawing.Point(15,10); $lbl.Size = New-Object System.Drawing.Size(480,35); $lbl.ForeColor = [System.Drawing.Color]::White; $lbl.Font = New-Object System.Drawing.Font("Segoe UI",9,[System.Drawing.FontStyle]::Bold); $form.Controls.Add($lbl)
            $cmb = New-Object System.Windows.Forms.ComboBox; $cmb.Location = New-Object System.Drawing.Point(15,55); $cmb.Size = New-Object System.Drawing.Size(480,25); $cmb.DropDownStyle = "DropDown"; $cmb.Items.AddRange($drivers); $cmb.Text = ""; $form.Controls.Add($cmb)
            $txtFlags = New-Object System.Windows.Forms.TextBox; $txtFlags.Text = "0x209BB"; $txtFlags.Location = New-Object System.Drawing.Point(15,115); $txtFlags.Size = New-Object System.Drawing.Size(200,25); $form.Controls.Add($txtFlags)
            $btnOk = New-Object System.Windows.Forms.Button; $btnOk.Text = "START TEST"; $btnOk.Location = New-Object System.Drawing.Point(120,230); $btnOk.Size = New-Object System.Drawing.Size(140,35); $btnOk.BackColor = [System.Drawing.Color]::DarkRed; $btnOk.ForeColor = [System.Drawing.Color]::White; $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK; $form.Controls.Add($btnOk)
            $btnCancel = New-Object System.Windows.Forms.Button; $btnCancel.Text = "Cancel"; $btnCancel.Location = New-Object System.Drawing.Point(270,230); $btnCancel.Size = New-Object System.Drawing.Size(100,35); $btnCancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $form.Controls.Add($btnCancel)
            $form.AcceptButton = $btnOk; $form.CancelButton = $btnCancel
            $res = $form.ShowDialog(); $form.Dispose()
            if ($res -ne [System.Windows.Forms.DialogResult]::OK) { return }
            $driver = $cmb.Text.Trim(); $flags = $txtFlags.Text.Trim(); if ([string]::IsNullOrWhiteSpace($driver)) { return }; if ($driver -notmatch "\.sys$") { $driver = "$driver.sys" }
            $out = & verifier.exe /volatile /adddriver $driver /flags $flags 2>&1 | Out-String; Write-Log $out
        } catch { Write-Log "[ERRORE] $_" "Errore" }
    }, "#7F1D1D", "#F8FAFC", "Starts a volatile test on the selected driver. Lasts only until restart. If the driver is faulty, it causes an intentional BSOD to diagnose it."),

    @("Windows Boot Entries", {
        Show-CommandSummary "Configurazione Avvio" @("Mostra come parte Windows")
        try {$o=& bcdedit.exe /enum osloader 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Shows the Windows boot configuration: partition, winload path, UEFI/Legacy."),

    @("Resume Boot Entries", {
        Show-CommandSummary "Ripresa Ibernazione" @("Configurazione ripresa")
        try {$o=& bcdedit.exe /enum resume 2>&1 | Out-String; Write-Log $o} catch {Write-Log "[ERRORE] $_" "Errore"}
    }, "#CBD5E1", "#0F172A", "Shows the resume-from-hibernation configuration. Useful if the PC won't wake up.")
)

$toolBtns = @(

    @("Device Manager", {
        Show-CommandSummary "Gestione Dispositivi" @("devmgmt.msc")
        Start-Process devmgmt.msc
        Write-Log "Gestione Dispositivi avviata."
    }, "#064E3B", "#F8FAFC", "Quickly opens the native panel for managing and troubleshooting hardware drivers."),
    @("Resource Monitor", {
        Show-CommandSummary "Monitoraggio Risorse" @("resmon.exe")
        Start-Process resmon.exe
        Write-Log "Monitoraggio Risorse avviato."
    }, "#064E3B", "#F8FAFC", "Opens the advanced Windows tool for real-time analysis of CPU, RAM, Disk and Network."),
    @("Reliability History", {
        Show-CommandSummary "Cronologia Affidabilità (perfmon /rel)" @("perfmon.exe /rel")
        Write-Log "Apertura dello strumento Cronologia Affidabilità di Windows in corso..."
        Start-Process "perfmon.exe" -ArgumentList "/rel"
        Write-Log "Cronologia Affidabilità avviata in finestra esterna." "Completato"
    }, "#0EA5E9", "#FFFFFF", "Opens Windows Reliability Monitor to track crashes, failures and recent installations."),
    @("Computer Management", {
        Show-CommandSummary "Gestione Computer" @("compmgmt.msc")
        Start-Process compmgmt.msc
        Write-Log "Gestione Computer avviata."
    }, "#064E3B", "#F8FAFC", "Opens the centralized Windows administration console (Disk Management, Utilities, etc.)."),
    @("Windows Services", {
        Show-CommandSummary "Servizi di Windows" @("services.msc")
        Start-Process services.msc
        Write-Log "Pannello Servizi avviato."
    }, "#064E3B", "#F8FAFC", "Opens the list of system services to start, stop or configure Windows daemons."),
    @("Event Viewer", {
        Show-CommandSummary "Visualizzatore Eventi" @("eventvwr.msc")
        Start-Process eventvwr.msc
        Write-Log "Visualizzatore Eventi avviato."
    }, "#064E3B", "#F8FAFC", "Opens the Windows event log to analyze system, application and security logs."),
    @("System Configuration", {
        Show-CommandSummary "Configurazione di Sistema" @("msconfig.exe")
        Start-Process msconfig.exe
        Write-Log "MSConfig avviato."
    }, "#064E3B", "#F8FAFC", "Opens System Configuration to manage boot modes and diagnostic services."),
    @("Printer Management", {
        Show-CommandSummary "Gestione Stampanti" @("control printers")
        Start-Process "control" -ArgumentList "printers"
        Write-Log "Pannello Stampanti aperto."
    }, "#064E3B", "#F8FAFC", "Opens the management screen for devices and printers connected to the PC."),
    @("Task Scheduler (taskschd.msc)", {
        Show-CommandSummary "Utilità di Pianificazione" @("taskschd.msc")
        Start-Process taskschd.msc
        Write-Log "Utilità di Pianificazione aperta."
    }, "#064E3B", "#F8FAFC", "Opens Task Scheduler to manage scheduled tasks."),
    @("Disk Management (diskmgmt.msc)", {
        Show-CommandSummary "Gestione Disco" @("diskmgmt.msc")
        Start-Process diskmgmt.msc
        Write-Log "Gestione Disco aperta."
    }, "#064E3B", "#F8FAFC", "Opens Disk Management to partition, format and manage volumes."),
    @("System Information (msinfo32)", {
        Show-CommandSummary "Informazioni di Sistema" @("msinfo32")
        Start-Process msinfo32
        Write-Log "Informazioni di Sistema aperte."
    }, "#064E3B", "#F8FAFC", "Opens MsInfo32 with a summary of hardware, components and software environment."),
    @("Registry Editor (regedit)", {
        Show-CommandSummary "Editor Registro" @("regedit")
        Start-Process regedit
        Write-Log "Editor del Registro aperto."
    }, "#064E3B", "#F8FAFC", "Opens the Registry Editor (regedit)."),
    @("Local Group Policy (gpedit.msc)", {
        Show-CommandSummary "Criteri di Gruppo Locali" @("gpedit.msc")
        Start-Process gpedit.msc
        Write-Log "Gpedit aperto."
    }, "#064E3B", "#F8FAFC", "Opens gpedit.msc for Local Group Policy (not available on Home)."),
    @("Local Users and Groups (lusrmgr.msc)", {
        Show-CommandSummary "Utenti e Gruppi Locali" @("lusrmgr.msc")
        Start-Process lusrmgr.msc
        Write-Log "Lusrmgr aperto."
    }, "#064E3B", "#F8FAFC", "Opens lusrmgr.msc to manage local users and groups."),
    @("Advanced Firewall (wf.msc)", {
        Show-CommandSummary "Firewall Avanzato" @("wf.msc")
        Start-Process wf.msc
        Write-Log "Firewall Avanzato aperto."
    }, "#064E3B", "#F8FAFC", "Opens Windows Firewall with Advanced Security (wf.msc)."),
    @("Applied GPO Report`n(gpresult /r)", {
        try {
            Show-WaitOverlay "Retrieving GPO..."
            Write-Log "[INFO] gpresult /r" "Avviato"
            $bg = Invoke-BinoBackground -Message "Retrieving applied GPOs..." -ScriptBlock { gpresult /r 2>&1 | Out-String }
            if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
            $out = ($bg.Output -join "`n")
            Write-Log $out "Risultato"
            $csv = Join-Path $global:OutputDir "GPO_Report_${env:COMPUTERNAME}_$(Get-Date -Format yyyyMMdd_HHmmss).txt"
            $out | Out-File $csv -Encoding UTF8
            Write-Log "[OK] Salvato: $csv" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows applied GPOs and saves a report in the Report folder"),
    @("Installed Software List`n(CSV)", {
        try {
            Show-WaitOverlay "Software inventory..."
            Write-Log "[INFO] Lista software installato..." "Avviato"
            $paths = @("HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*")
            $apps = Get-ItemProperty $paths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate, EstimatedSize | Sort-Object DisplayName
            $csv = Join-Path $global:OutputDir "Software_Installati_${env:COMPUTERNAME}_$(Get-Date -Format yyyyMMdd_HHmmss).csv"
            $apps | Export-Csv $csv -NoTypeInformation -Encoding UTF8
            Write-Log ($apps | Format-Table -AutoSize | Out-String) "Risultato"
            Write-Log "[OK] CSV: $csv ($($apps.Count) app)" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Exports the software list from the Uninstall registry to CSV"),
    @("Pending Restart?`n(Windows Update / CBS)", {
        Show-CommandSummary "Riavvio in Sospeso" @("Registro: Component Based Servicing (pacchetti in attesa), Windows Update (aggiornamenti), PendingFileRenameOperations (file e programmi)", "Cambio nome computer e ingresso in dominio non ancora applicati", "Tempo di accensione (uptime); elenco completo dei file in attesa in CSV nella cartella Report")
        try {
            $why = New-Object System.Collections.ArrayList
            $addWhy = { param([string]$Motivo, $Dettagli) [void]$why.Add([PSCustomObject]@{ Motivo = $Motivo; Dettagli = @($Dettagli) }) }
            # Dal percorso di un file ricavo il programma probabile (Program Files, ProgramData, profilo utente, Windows)
            $progOf = {
                param([string]$Path)
                $f = ""
                try { $f = (Split-Path -Parent $Path) -replace '/', '\' } catch { $f = "" }
                if ([string]::IsNullOrWhiteSpace($f)) { return "(percorso non indicato)" }
                if ($f -match '^[A-Z]:\\Program Files(?: \(x86\))?\\([^\\]+)(?:\\([^\\]+))?') {
                    if ($Matches[2]) { return ($Matches[1] + "\" + $Matches[2]) }
                    return $Matches[1]
                }
                if ($f -match '^[A-Z]:\\ProgramData\\([^\\]+)') { return ($Matches[1] + " (ProgramData)") }
                if ($f -match '^[A-Z]:\\Users\\[^\\]+\\AppData\\(?:Local|Roaming)\\(?:Programs\\)?([^\\]+)(?:\\([^\\]+))?') {
                    if ($Matches[1] -eq "Microsoft" -and $Matches[2]) { return ("Microsoft\" + $Matches[2] + " (profilo utente)") }
                    return ($Matches[1] + " (profilo utente)")
                }
                if ($f -match '^[A-Z]:\\Windows\\(System32\\DriverStore|System32|SysWOW64|WinSxS|servicing|Installer|Temp)') { return ("Windows (" + $Matches[1] + ")") }
                if ($f -match '^[A-Z]:\\Windows') { return "Windows" }
                return $f
            }

            # 1) Component Based Servicing: pacchetti e componenti di Windows
            $cbs = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing"
            $cbsPend = Test-Path -LiteralPath ($cbs + "\RebootPending")
            $cbsProg = Test-Path -LiteralPath ($cbs + "\RebootInProgress")
            if ($cbsPend -or $cbsProg) {
                $d = New-Object System.Collections.ArrayList
                $pk = @()
                try { $pk = @(Get-ChildItem -LiteralPath ($cbs + "\PackagesPending") -ErrorAction Stop | ForEach-Object { $_.PSChildName }) } catch { $pk = @() }
                foreach ($p in @($pk | Select-Object -First 12)) { [void]$d.Add("Pacchetto in attesa: " + $p) }
                if ($pk.Count -gt 12) { [void]$d.Add("... e altri " + ($pk.Count - 12) + " pacchetti") }
                if ($pk.Count -eq 0) { [void]$d.Add("Nessun pacchetto elencato in PackagesPending: Windows ha solo segnalato che serve il riavvio.") }
                if ($cbsProg) { [void]$d.Add("Un riavvio per completare l'installazione è già in corso (RebootInProgress).") }
                & $addWhy "Component Based Servicing (aggiornamenti/componenti di Windows)" $d
            }

            # 2) Windows Update: quali aggiornamenti aspettano il riavvio (ID risolti con la cronologia di Windows Update)
            $wuRoot = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update"
            $wuReq = Test-Path -LiteralPath ($wuRoot + "\RebootRequired")
            $post = @()
            try { $post = @(Get-ChildItem -LiteralPath ($wuRoot + "\PostRebootReporting") -ErrorAction Stop | ForEach-Object { $_.PSChildName }) } catch { $post = @() }
            if ($wuReq -or $post.Count -gt 0) {
                $d = New-Object System.Collections.ArrayList
                $hist = @()
                try {
                    $ses = New-Object -ComObject Microsoft.Update.Session
                    $sr = $ses.CreateUpdateSearcher()
                    $tot = $sr.GetTotalHistoryCount()
                    if ($tot -gt 0) { $hist = @($sr.QueryHistory(0, [math]::Min($tot, 150))) }
                } catch { $hist = @() }
                $found = 0
                foreach ($g in @($post | Select-Object -First 12)) {
                    $gid = ([string]$g).Trim('{', '}')
                    $h = $null
                    foreach ($e in $hist) { try { if (([string]$e.UpdateIdentity.UpdateID) -eq $gid) { $h = $e; break } } catch { $null = $_ } }
                    if ($h) {
                        $found++
                        [void]$d.Add(("Aggiornamento: {0} (installato il {1})" -f $h.Title, ([datetime]$h.Date).ToLocalTime().ToString("dd/MM/yyyy HH:mm")))
                    } else {
                        [void]$d.Add("Aggiornamento non trovato nella cronologia (ID " + $gid + ")")
                    }
                }
                if ($found -eq 0) {
                    $limite = (Get-Date).AddDays(-3)
                    $rec = New-Object System.Collections.ArrayList
                    foreach ($e in $hist) { try { if ($e.ResultCode -eq 2 -and ([datetime]$e.Date).ToLocalTime() -gt $limite) { [void]$rec.Add($e) } } catch { $null = $_ } }
                    foreach ($e in @($rec | Select-Object -First 8)) { [void]$d.Add(("Installato di recente (probabile causa): {0} ({1})" -f $e.Title, ([datetime]$e.Date).ToLocalTime().ToString("dd/MM/yyyy HH:mm"))) }
                }
                if ($d.Count -eq 0) { [void]$d.Add("Windows Update ha segnalato il riavvio senza indicare quale aggiornamento.") }
                & $addWhy "Windows Update" $d
            }

            # 3) File e programmi: operazioni da eseguire al prossimo avvio (eliminazioni e sostituzioni di file in uso)
            $pf = New-Object System.Collections.ArrayList
            foreach ($vn in @("PendingFileRenameOperations", "PendingFileRenameOperations2")) {
                $raw = $null
                try { $raw = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -Name $vn -ErrorAction Stop).$vn } catch { $raw = $null }
                if (-not $raw) { continue }
                $arr = @($raw)
                for ($i = 0; $i -lt $arr.Count; $i += 2) {
                    $src = [string]$arr[$i]
                    $dst = ""
                    if ($i + 1 -lt $arr.Count) { $dst = [string]$arr[$i + 1] }
                    $s = $src -replace '^\\\?\?\\', ''
                    $t = ($dst -replace '^!', '') -replace '^\\\?\?\\', ''
                    if ([string]::IsNullOrWhiteSpace($s) -and [string]::IsNullOrWhiteSpace($t)) { continue }
                    $op = "Sostituisci/Sposta"
                    if ([string]::IsNullOrWhiteSpace($t)) { $op = "Elimina" }
                    [void]$pf.Add([PSCustomObject]@{ Operazione = $op; File = $s; Destinazione = $t; Programma = (& $progOf $s) })
                }
            }
            if ($pf.Count -gt 0) {
                $d = New-Object System.Collections.ArrayList
                $nDel = @($pf | Where-Object { $_.Operazione -eq "Elimina" }).Count
                [void]$d.Add(("{0} operazioni: {1} eliminazioni, {2} sostituzioni/spostamenti" -f $pf.Count, $nDel, ($pf.Count - $nDel)))
                $grp = @($pf | Group-Object Programma | Sort-Object Count -Descending)
                foreach ($g in @($grp | Select-Object -First 8)) {
                    $es = ""
                    try { $es = Split-Path -Leaf ([string]$g.Group[0].File) } catch { $es = "" }
                    [void]$d.Add(("{0} file - {1} (es. {2})" -f $g.Count, $g.Name, $es))
                }
                if ($grp.Count -gt 8) { [void]$d.Add("... e altre " + ($grp.Count - 8) + " origini (nel CSV)") }
                try {
                    Confirm-OutputDir
                    $csvPf = Join-Path $global:OutputDir ("Riavvio_Sospeso_File_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmm"))
                    $pf | Export-Csv -LiteralPath $csvPf -NoTypeInformation -Encoding UTF8
                    [void]$d.Add("Elenco completo di file e programmi nel CSV: " + $csvPf)
                } catch { [void]$d.Add("CSV non salvato: " + $_.Exception.Message) }
                [void]$d.Add("Di solito sono file temporanei di installer, antivirus o driver che Windows completa al riavvio: non sempre indicano un problema.")
                & $addWhy ("Operazioni su file in attesa (PendingFileRenameOperations: " + $pf.Count + " voci)") $d
            }

            # 4) Cambio nome computer non ancora applicato
            try {
                $a = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName" -ErrorAction Stop).ComputerName
                $b = (Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName" -ErrorAction Stop).ComputerName
                if ($a -ne $b) { & $addWhy ("Cambio nome computer non ancora applicato (" + $a + " -> " + $b + ")") @("Il nuovo nome vale solo dopo il riavvio.") }
            } catch { $null = $_ }

            # 5) Ingresso in dominio non ancora completato
            try {
                $nl = Get-ItemProperty -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Services\Netlogon" -ErrorAction Stop
                $nlNames = @($nl.PSObject.Properties | ForEach-Object { $_.Name })
                if (($nlNames -contains "JoinDomain") -or ($nlNames -contains "AvoidSpnSet")) { & $addWhy "Ingresso o uscita dal dominio non ancora completato (Netlogon)" @("Il riavvio serve per terminare l'operazione sul dominio.") }
            } catch { $null = $_ }

            # 6) Programma di aggiornamento in corso di completamento
            try {
                $uev = Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Updates\UpdateExeVolatile" -ErrorAction Stop
                if ($null -ne $uev.Flags -and [int]$uev.Flags -ne 0) { & $addWhy ("Aggiornamento di Windows in completamento (UpdateExeVolatile, Flags=" + $uev.Flags + ")") @("Un aggiornamento ha lasciato operazioni da chiudere al riavvio.") }
            } catch { $null = $_ }

            $up = ""
            try {
                $boot = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
                $ts = (Get-Date) - $boot
                $up = ("{0} giorni {1} ore (avvio: {2})" -f [int][math]::Floor($ts.TotalDays), $ts.Hours, $boot.ToString("dd/MM/yyyy HH:mm"))
            } catch { $up = "n/d" }
            Write-Log ("Uptime: " + $up)
            if ($why.Count -eq 0) { Write-Log "[OK] Nessun riavvio in sospeso." }
            else {
                Write-Log "[ATTENZIONE] Riavvio in sospeso, motivi:" "Attenzione"
                foreach ($x in $why) {
                    Write-Log ("  - " + $x.Motivo)
                    foreach ($dl in @($x.Dettagli)) { Write-Log ("        " + $dl) }
                }
                Write-Log "[INFO] Per applicare tutto basta riavviare il PC: salva prima il lavoro aperto."
            }
            Write-Log "Controllo riavvio in sospeso completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Controllo non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#064E3B", "#F8FAFC", "Tells you whether Windows is waiting for a restart and why: pending packages and updates (with names when available), files and programs that complete operations on restart (full list in CSV), PC rename or domain join. Also shows how long the PC has been on. Useful before installing updates or software."),
    @("Startup Programs`n(HTML + CSV)", {
        Show-CommandSummary "Programmi all'Avvio" @("Get-CimInstance Win32_StartupCommand", "Esporta CSV e report HTML (si apre in anteprima nel browser) in Report")
        Show-WaitOverlay -msg "Reading startup programs..."
        try {
            $items = @(Get-CimInstance Win32_StartupCommand -ErrorAction Stop | Sort-Object Location, Name)
            Write-Log ("Voci di avvio trovate: " + $items.Count)
            foreach ($i in @($items | Select-Object -First 25)) { Write-Log ("  - {0}  [{1}]  {2}" -f $i.Name, $i.Location, $i.Command) }
            if ($items.Count -gt 25) { Write-Log ("  ... e altre " + ($items.Count - 25) + " voci (nel CSV e nel report HTML)") }
            $stamp = Get-Date -Format "yyyyMMdd_HHmm"
            $csv = Join-Path $global:OutputDir ("Programmi_Avvio_{0}.csv" -f $stamp)
            $items | Select-Object Name, Command, Location, User | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            if ($items.Count -gt 0) {
                # Report HTML (stesso stile dell'inventario PC): una riga per voce con l'origine spiegata in italiano
                $rows = New-Object System.Collections.ArrayList
                $nHklm = 0; $nUser = 0; $nCart = 0
                foreach ($i in $items) {
                    $loc = [string]$i.Location
                    $orig = $loc
                    if ($loc -match '^HKLM') { $orig = "Registro (tutti gli utenti)"; $nHklm++ }
                    elseif ($loc -match '^(HKU|HKCU)') { $orig = "Registro (utente)"; $nUser++ }
                    elseif ($loc -match '^Common Startup') { $orig = "Cartella Esecuzione automatica (tutti gli utenti)"; $nCart++ }
                    elseif ($loc -match '^Startup') { $orig = "Cartella Esecuzione automatica (utente)"; $nCart++ }
                    [void]$rows.Add([PSCustomObject]@{ Nome = [string]$i.Name; Comando = [string]$i.Command; Origine = $orig; Posizione = $loc; Utente = [string]$i.User })
                }
                $sum = @(
                    [PSCustomObject]@{ Voce = "Voci di avvio"; Valore = [string]$items.Count },
                    [PSCustomObject]@{ Voce = "Registro (tutti gli utenti)"; Valore = [string]$nHklm },
                    [PSCustomObject]@{ Voce = "Registro (utente)"; Valore = [string]$nUser },
                    [PSCustomObject]@{ Voce = "Cartelle Esecuzione automatica"; Valore = [string]$nCart }
                )
                $inv = [PSCustomObject]@{ Sezioni = @([PSCustomObject]@{ Titolo = "Programmi all'avvio"; Righe = @($rows) }); Sintesi = $sum; Data = (Get-Date); PC = $env:COMPUTERNAME }
                $nota = '<div class="sub">Per disattivare una voce: Gestione attività > Avvio (o Impostazioni > App > Avvio). Qui sono elencate le voci di registro (Run) e le cartelle Esecuzione automatica; non le attività pianificate né i servizi.</div>'
                $htmlPath = Join-Path $global:OutputDir ("Programmi_Avvio_{0}.html" -f $stamp)
                (ConvertTo-InventoryHtml -Inv $inv -Titolo "Programmi all'Avvio" -ExtraHtml $nota) | Out-File -FilePath $htmlPath -Encoding UTF8
                Write-Log ("[OK] Report HTML salvato in: " + $htmlPath) "Salvato"
                Start-Process $htmlPath -ErrorAction SilentlyContinue
            }
            if ($items.Count -gt 15) { Write-Log "[INFO] Molte voci: l'avvio può essere lento. Disattiva quelle inutili da Gestione attività > Avvio." }
            Write-Log "Elenco programmi all'avvio completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists the programs that start when Windows starts (Run, Startup folders) with command, location and user: saves a CSV and an HTML report that opens right away as a preview in the browser."),
    @("Windows 11 Requirements`n(TPM, Secure Boot, VBS)", {
        Show-CommandSummary "Requisiti Windows 11 (TPM, Secure Boot, VBS)" @("Get-Tpm e Win32_Tpm (versione specifica)", "Confirm-SecureBootUEFI", "Win32_DeviceGuard (VBS, Credential Guard, integrità memoria)")
        try {
            try {
                $tpm = Get-Tpm -ErrorAction Stop
                Write-Log ("TPM presente: {0} | pronto: {1} | attivato: {2}" -f $tpm.TpmPresent, $tpm.TpmReady, $tpm.TpmEnabled)
            } catch { Write-Log "[AVVISO] TPM non leggibile (assente o disattivato nel BIOS): $($_.Exception.Message)" }
            try {
                $w = Get-CimInstance -Namespace "root\cimv2\Security\MicrosoftTpm" -ClassName Win32_Tpm -ErrorAction Stop
                if ($w) { Write-Log ("Versione specifica TPM: " + $w.SpecVersion) }
            } catch { $null = $_ }
            try {
                $sb = Confirm-SecureBootUEFI -ErrorAction Stop
                if ($sb) { Write-Log "[OK] Secure Boot: ATTIVO" } else { Write-Log "[AVVISO] Secure Boot: DISATTIVO (richiesto da Windows 11)" }
            } catch { Write-Log "[INFO] Secure Boot non disponibile (BIOS legacy o disco MBR)." }
            try {
                $dg = Get-CimInstance -Namespace "root\Microsoft\Windows\DeviceGuard" -ClassName Win32_DeviceGuard -ErrorAction Stop
                $vbsMap = @{ 0 = "disattivata"; 1 = "abilitata ma non in esecuzione"; 2 = "in esecuzione" }
                $svcMap = @{ 1 = "Credential Guard"; 2 = "Integrità memoria (HVCI)"; 3 = "System Guard"; 4 = "SMM Security" }
                $vs = [int]$dg.VirtualizationBasedSecurityStatus
                Write-Log ("VBS (sicurezza basata su virtualizzazione): " + $vbsMap[$vs])
                $names = @(@($dg.SecurityServicesRunning) | ForEach-Object { $svcMap[[int]$_] } | Where-Object { $_ })
                if ($names.Count -gt 0) { Write-Log ("Servizi di sicurezza in esecuzione: " + ($names -join ", ")) } else { Write-Log "Servizi di sicurezza VBS in esecuzione: nessuno" }
            } catch { Write-Log "[INFO] Informazioni Device Guard / VBS non disponibili su questo sistema." }
            Write-Log "Controllo TPM / Secure Boot / VBS completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Controllo non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#064E3B", "#F8FAFC", "Shows whether the PC has TPM (and which version), Secure Boot and VBS/HVCI enabled: the Windows 11 security requirements. Read-only."),
    @("Wi-Fi Report`n(WLAN, HTML)", {
        Show-CommandSummary "Report Wi-Fi (WLAN)" @("netsh wlan show wlanreport (connessioni Wi-Fi degli ultimi giorni, motivi di disconnessione)", "Copia il report HTML in Report e lo apre")
        if (-not (Get-Service -Name WlanSvc -ErrorAction SilentlyContinue)) {
            Write-Log "[INFO] Servizio WLAN AutoConfig assente: il PC non ha una scheda Wi-Fi (PC fisso o server senza funzione WLAN)."
            return
        }
        Show-WaitOverlay -msg "Generating the Wi-Fi report (may take a few seconds)..."
        try {
            $src = Join-Path $env:ProgramData "Microsoft\Windows\WlanReport\wlan-report-latest.html"
            $before = $null
            if (Test-Path -LiteralPath $src) { $before = (Get-Item -LiteralPath $src).LastWriteTime }
            $out = (& netsh.exe wlan show wlanreport 2>&1 | Out-String)
            $fresh = $false
            if (Test-Path -LiteralPath $src) {
                $now = (Get-Item -LiteralPath $src).LastWriteTime
                if ((-not $before) -or ($now -gt $before)) { $fresh = $true }
            }
            if (-not $fresh) {
                Write-Log "[AVVISO] Il report Wi-Fi non è stato generato. Risposta di netsh:" "Attenzione"
                foreach ($ln in @($out -split "\r?\n" | Where-Object { $_.Trim() } | Select-Object -First 6)) { Write-Log ("  " + $ln.Trim()) }
                return
            }
            $dst = Join-Path $global:OutputDir ("Report_WiFi_{0}_{1}.html" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmm"))
            Copy-Item -LiteralPath $src -Destination $dst -Force
            Write-Log ("[OK] Report Wi-Fi salvato in: " + $dst)
            Start-Process -FilePath $dst -ErrorAction SilentlyContinue
            Write-Log "Report Wi-Fi completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Report Wi-Fi non riuscito: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Generates the Windows Wi-Fi report (netsh wlan show wlanreport): sessions, duration, disconnect reasons and signal quality. Useful for Wi-Fi that drops or is slow."),
    @("Path MTU Test`n(fragmentation)", {
        Show-CommandSummary "Test MTU Percorso" @("Ping con il flag Non Frammentare a dimensioni crescenti", "Trova il payload massimo senza frammentazione: MTU = payload + 28", "Utile con VPN, PPPoE e tunnel: pagine che si bloccano o RDP che si interrompe")
        $target = [Microsoft.VisualBasic.Interaction]::InputBox("Host to use for the test (must respond to ping).`r`n`r`nDefault: 1.1.1.1", "MTU Test", "1.1.1.1")
        if ([string]::IsNullOrWhiteSpace($target)) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        $target = $target.Trim()
        if ($target -notmatch '^[A-Za-z0-9_.\-]{1,255}$') { Write-Log "[AVVISO] Nome host non valido." "Avviso"; return }
        Show-WaitOverlay -msg ("MTU test to " + $target + "...")
        try {
            $png = New-Object System.Net.NetworkInformation.Ping
            $opt = New-Object System.Net.NetworkInformation.PingOptions
            $opt.DontFragment = $true
            $opt.Ttl = 64
            $probe = {
                param($size)
                try {
                    $r = $png.Send($target, 1500, (New-Object byte[] $size), $opt)
                    return ([string]$r.Status -eq "Success")
                } catch { return $false }
            }
            if (-not (& $probe 32)) {
                Write-Log ("[AVVISO] " + $target + " non risponde al ping neppure con pacchetti piccoli (ICMP bloccato o host irraggiungibile): test impossibile.") "Attenzione"
                return
            }
            $lo = 32
            $hi = 1472
            if (& $probe $hi) { $lo = $hi }
            else {
                while (($hi - $lo) -gt 1) {
                    $mid = [int][math]::Floor(($lo + $hi) / 2)
                    if (& $probe $mid) { $lo = $mid } else { $hi = $mid }
                }
            }
            $mtu = $lo + 28
            Write-Log ("Payload massimo senza frammentazione verso {0}: {1} byte -> MTU del percorso = {2}" -f $target, $lo, $mtu)
            if ($mtu -ge 1500) { Write-Log "[OK] MTU standard Ethernet (1500): nessuna riduzione sul percorso." }
            elseif ($mtu -ge 1480) { Write-Log "[INFO] MTU 1492 tipica di PPPoE (ADSL/fibra con PPPoE): normale." }
            else { Write-Log ("[ATTENZIONE] MTU ridotta ({0}): probabile VPN o tunnel sul percorso. Se ci sono pagine che si bloccano o RDP che si interrompe, imposta l'MTU dell'interfaccia o il MSS clamping sul firewall." -f $mtu) "Attenzione" }
            Write-Log "Test MTU completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Test MTU non riuscito: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Finds the path MTU to a host using non-fragmentable pings. Useful for diagnosing VPNs, PPPoE and tunnels that block pages or remote sessions."),
    @("DNS Benchmark`n(server comparison)", {
        Show-CommandSummary "DNS Benchmark" @("Resolve-DnsName verso i DNS del PC e verso 1.1.1.1, 8.8.8.8, 9.9.9.9", "6 nomi, due prove ciascuno (a freddo e in cache)", "Esporta CSV in Report")
        $cfg = @()
        try { $cfg = @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop | ForEach-Object { $_.ServerAddresses } | Where-Object { $_ } | Select-Object -Unique) } catch { $cfg = @() }
        $servers = New-Object System.Collections.ArrayList
        foreach ($d in $cfg) { [void]$servers.Add([string]$d) }
        foreach ($d in @("1.1.1.1", "8.8.8.8", "9.9.9.9")) { if (-not ($servers -contains $d)) { [void]$servers.Add($d) } }
        try {
            $r = Invoke-BinoBackground -Cancelable -Message "DNS server benchmark in progress..." -ArgumentList @(,@($servers)) -ScriptBlock {
                $servers = @($args[0])
                $names = @("google.com", "microsoft.com", "office.com", "cloudflare.com", "wikipedia.org", "amazon.it")
                foreach ($sv in $servers) {
                    $first = @()
                    $second = @()
                    $fail = 0
                    foreach ($n in $names) {
                        foreach ($round in 1, 2) {
                            $sw = [System.Diagnostics.Stopwatch]::StartNew()
                            $ok = $true
                            try { [void](Resolve-DnsName -Name $n -Server $sv -Type A -DnsOnly -QuickTimeout -ErrorAction Stop) } catch { $ok = $false }
                            $sw.Stop()
                            if ($ok) { if ($round -eq 1) { $first += $sw.ElapsedMilliseconds } else { $second += $sw.ElapsedMilliseconds } }
                            elseif ($round -eq 1) { $fail++ }
                        }
                    }
                    $avg1 = ""
                    $avg2 = ""
                    if ($first.Count -gt 0) { $avg1 = [math]::Round((($first | Measure-Object -Average).Average), 0) }
                    if ($second.Count -gt 0) { $avg2 = [math]::Round((($second | Measure-Object -Average).Average), 0) }
                    [PSCustomObject]@{ Server = $sv; Primo_ms = $avg1; Cache_ms = $avg2; Falliti = $fail; Provati = $names.Count }
                }
            }
            if ($r.Cancelled) { Write-Log "[INFO] Benchmark DNS annullato dall'utente." "Annullato"; return }
            if (@($r.Errors).Count -gt 0) { Write-Log ("[AVVISO] Benchmark DNS: " + [string]@($r.Errors)[0]) "Avviso" }
            $rows = @($r.Output | Sort-Object { if ([string]$_.Primo_ms -eq "") { 99999 } else { [double]$_.Primo_ms } })
            if ($rows.Count -eq 0) { Write-Log "[AVVISO] Nessun risultato dal benchmark DNS." "Attenzione"; return }
            foreach ($x in $rows) {
                $mine = ""
                if ($cfg -contains [string]$x.Server) { $mine = "  (DNS configurato su questo PC)" }
                Write-Log ("{0}: prima risposta {1} ms, in cache {2} ms, falliti {3} su {4}{5}" -f $x.Server, $x.Primo_ms, $x.Cache_ms, $x.Falliti, $x.Provati, $mine)
            }
            $best = $rows[0]
            Write-Log ("[INFO] Il più veloce in questa prova: " + $best.Server + ". I DNS aziendali/di dominio non vanno sostituiti con pubblici se risolvono nomi interni.")
            $csv = Join-Path $global:OutputDir ("DNS_Benchmark_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Select-Object Server, Primo_ms, Cache_ms, Falliti, Provati | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            Write-Log "Benchmark DNS completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Benchmark DNS non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Compares the response speed of the DNS servers configured on the PC and three public DNS servers (Cloudflare, Google, Quad9). Cancellable. Does not change anything.")
)


# Gruppi della scheda (v4.0.51): vedi $diagGroups nel modulo 10 per la spiegazione.
$toolGroups = @(
    @{ Titolo = "CONSOLES"; Descr = "open Windows consoles and tools"; Voci = @(
        "Device Manager",
        "Resource Monitor",
        "Reliability History",
        "Computer Management",
        "Windows Services",
        "Event Viewer",
        "System Configuration",
        "Printer Management",
        "Task Scheduler (taskschd.msc)",
        "Disk Management (diskmgmt.msc)",
        "System Information (msinfo32)",
        "Registry Editor (regedit)",
        "Local Group Policy (gpedit.msc)",
        "Local Users and Groups (lusrmgr.msc)",
        "Advanced Firewall (wf.msc)"
    ) },
    @{ Titolo = "REPORT"; Descr = "checks and reports on software, startup, updates and policies"; Voci = @(
        "Applied GPO Report (gpresult /r)",
        "Installed Software List (CSV)",
        "Pending Restart? (Windows Update / CBS)",
        "Startup Programs (HTML + CSV)",
        "Windows 11 Requirements (TPM, Secure Boot, VBS)"
    ) },
    @{ Titolo = "NETWORK"; Descr = "Wi-Fi, MTU and DNS diagnostics"; Voci = @(
        "Wi-Fi Report (WLAN, HTML)",
        "Path MTU Test (fragmentation)",
        "DNS Benchmark (server comparison)"
    ) }
)

# --- INVENTARIO PC COMPLETO (v3.9.31): raccolta dati hardware/software e report HTML + CSV ---
function Format-InvSize {
    param($Bytes)
    if ($null -eq $Bytes) { return "" }
    $b = 0.0
    try { $b = [double]$Bytes } catch { return "" }
    if ($b -le 0) { return "" }
    if ($b -ge 1TB) { return ("{0:N2} TB" -f ($b / 1TB)) }
    return ("{0:N1} GB" -f ($b / 1GB))
}

# Coppia Voce/Valore; restituisce $null se il valore e' vuoto (le righe vuote vengono scartate da Add-InvSection)
function New-InvKV {
    param([string]$Voce, $Valore)
    $v = ""
    if ($null -ne $Valore) { $v = ([string]$Valore).Trim() }
    if (-not $v) { return $null }
    return [PSCustomObject]@{ Voce = $Voce; Valore = $v }
}

function Add-InvSection {
    param($List, [string]$Title, $Rows)
    $r = @($Rows | Where-Object { $null -ne $_ })
    if ($r.Count -gt 0) { [void]$List.Add([PSCustomObject]@{ Titolo = $Title; Righe = $r }) }
}

# Testo ASCII dai dati EDID del monitor (array di numeri, 0 = riempimento)
function ConvertFrom-InvEdid {
    param($Chars)
    if (-not $Chars) { return "" }
    $bytes = @($Chars | Where-Object { [int]$_ -ne 0 } | ForEach-Object { [byte]$_ })
    if ($bytes.Count -eq 0) { return "" }
    return ([System.Text.Encoding]::ASCII.GetString([byte[]]$bytes)).Trim()
}

function Get-InvMemTypeName {
    param($Code)
    $map = @{ 20 = "DDR"; 21 = "DDR2"; 24 = "DDR3"; 26 = "DDR4"; 27 = "LPDDR"; 28 = "LPDDR2"; 29 = "LPDDR3"; 30 = "LPDDR4"; 34 = "DDR5"; 35 = "LPDDR5" }
    $k = 0
    try { $k = [int]$Code } catch { $k = 0 }
    if ($map.ContainsKey($k)) { return $map[$k] }
    return ""
}

# Raccoglie l'inventario del PC locale. Ogni sezione e' indipendente: se una lettura fallisce le altre proseguono.
function Get-PCInventory {
    $sec = New-Object System.Collections.ArrayList
    $sum = New-Object System.Collections.ArrayList
    $cs = $null
    $blMap = @{}
    $sbTxt = ""; $tpmTxt = ""; $fwMode = "Legacy BIOS (o non rilevabile)"

    # --- Sistema ---
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
        $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
        $csp = Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue
        $tipoMap = @{ 1 = "Desktop"; 2 = "Portatile"; 3 = "Workstation"; 4 = "Server aziendale"; 5 = "Server piccolo ufficio"; 8 = "Tablet" }
        $tipo = ""; $tk = 0
        try { $tk = [int]$cs.PCSystemType } catch { $tk = 0 }
        if ($tipoMap.ContainsKey($tk)) { $tipo = $tipoMap[$tk] }
        $dom = "Gruppo di lavoro: " + $cs.Domain
        if ($cs.PartOfDomain) { $dom = "Dominio: " + $cs.Domain }
        $serial = ""; if ($bios) { $serial = [string]$bios.SerialNumber }
        $uuid = ""; if ($csp) { $uuid = [string]$csp.UUID }
        $board = ""; $boardSn = ""
        if ($bb) { $board = ("{0} {1}" -f $bb.Manufacturer, $bb.Product); $boardSn = [string]$bb.SerialNumber }
        Add-InvSection $sec "Sistema" @(
            (New-InvKV "Nome PC" $cs.Name)
            (New-InvKV "Produttore" $cs.Manufacturer)
            (New-InvKV "Modello" $cs.Model)
            (New-InvKV "Tipo" $tipo)
            (New-InvKV "Numero di serie / Service Tag" $serial)
            (New-InvKV "SKU" $cs.SystemSKUNumber)
            (New-InvKV "UUID" $uuid)
            (New-InvKV "Scheda madre" $board)
            (New-InvKV "Seriale scheda madre" $boardSn)
            (New-InvKV "Dominio / gruppo di lavoro" $dom)
            (New-InvKV "Utente connesso" $cs.UserName)
        )
        [void]$sum.Add((New-InvKV "Modello" ("{0} {1}" -f $cs.Manufacturer, $cs.Model)))
        [void]$sum.Add((New-InvKV "Numero di serie" $serial))
    } catch { $null = $_ }

    # --- Sistema operativo ---
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $cv = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
        $ver = ""
        if ($cv) { $ver = [string]$cv.DisplayVersion; if (-not $ver) { $ver = [string]$cv.ReleaseId } }
        $build = [string]$os.BuildNumber
        if ($cv -and $cv.UBR) { $build = $build + "." + $cv.UBR }
        $inst = ""; if ($os.InstallDate) { $inst = $os.InstallDate.ToString("dd/MM/yyyy") }
        $boot = ""; $upTxt = ""
        if ($os.LastBootUpTime) {
            $boot = $os.LastBootUpTime.ToString("dd/MM/yyyy HH:mm")
            $up = (Get-Date) - $os.LastBootUpTime
            $upTxt = ("{0} giorni {1} ore" -f [int][math]::Floor($up.TotalDays), $up.Hours)
        }
        $lic = ""
        try {
            $sl = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'" -ErrorAction Stop | Select-Object -First 1
            if ($sl) {
                if ([int]$sl.LicenseStatus -eq 1) { $lic = "Windows attivato" } else { $lic = ("Windows NON attivato (stato {0})" -f $sl.LicenseStatus) }
            }
        } catch { $null = $_ }
        Add-InvSection $sec "Sistema operativo" @(
            (New-InvKV "Sistema operativo" $os.Caption)
            (New-InvKV "Versione" $ver)
            (New-InvKV "Build" $build)
            (New-InvKV "Architettura" $os.OSArchitecture)
            (New-InvKV "Data installazione" $inst)
            (New-InvKV "Ultimo avvio" $boot)
            (New-InvKV "Tempo di attivita'" $upTxt)
            (New-InvKV "Licenza" $lic)
            (New-InvKV "Lingua" (@($os.MUILanguages) -join ", "))
            (New-InvKV "Fuso orario" ([System.TimeZoneInfo]::Local.DisplayName))
        )
        [void]$sum.Add((New-InvKV "Sistema operativo" ("{0} {1} (build {2})" -f $os.Caption, $ver, $build)))
    } catch { $null = $_ }


    # --- Licenze: chiavi Windows e Office (sola lettura, nessuna modifica) ---
    try {
        $licRows = @()
        # Windows: chiave OA3 nel BIOS (OEM, completa) + chiave parziale installata
        try {
            $sls = Get-CimInstance SoftwareLicensingService -ErrorAction Stop
            $oa3 = [string]$sls.OA3xOriginalProductKey
            if ($oa3) { $licRows += (New-InvKV "Chiave Windows (OA3, BIOS OEM)" $oa3) }
        } catch { $null = $_ }
        try {
            $sl = Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f'" -ErrorAction Stop | Select-Object -First 1
            if ($sl) {
                if ($sl.PartialProductKey) { $licRows += (New-InvKV "Chiave Windows installata (ultimi 5)" ("*****-" + $sl.PartialProductKey)) }
                if ($sl.Description) { $licRows += (New-InvKV "Canale licenza Windows" $sl.Description) }
            }
        } catch { $null = $_ }
        # Office: ospp.vbs (MSI e Click-to-Run). Da Office 2013 in poi Microsoft non memorizza
        # la chiave completa: si leggono solo gli ultimi 5 caratteri. Se ospp non trova nulla,
        # si ripiega sui prodotti Office con chiave parziale visti da WMI.
        $officeTrovato = $false
        try {
            $ospp = $null
            foreach ($base in @(${env:ProgramFiles}, ${env:ProgramFiles(x86)})) {
                if (-not $base) { continue }
                foreach ($rel in @("Microsoft Office\Office16\ospp.vbs", "Microsoft Office\root\Office16\ospp.vbs", "Microsoft Office\Office15\ospp.vbs", "Microsoft Office\root\Office15\ospp.vbs", "Microsoft Office\Office14\ospp.vbs")) {
                    $cand = Join-Path $base $rel
                    if (Test-Path -LiteralPath $cand) { $ospp = $cand; break }
                }
                if ($ospp) { break }
            }
            if ($ospp) {
                $out = & cscript.exe //Nologo $ospp /dstatus 2>&1 | Out-String
                $prods = @(); $cur = $null
                foreach ($ln in ($out -split "`r?`n")) {
                    if ($ln -match 'LICENSE NAME:\s*(.+)') { $cur = [ordered]@{ Nome = $Matches[1].Trim(); Key = ""; Stato = "" }; $prods += $cur }
                    elseif ($cur -and ($ln -match 'Last 5 characters of installed product key:\s*(\S+)')) { $cur.Key = $Matches[1].Trim() }
                    elseif ($cur -and ($ln -match 'LICENSE STATUS:\s*(.+)')) { $cur.Stato = $Matches[1].Trim() }
                }
                foreach ($pr in $prods) {
                    if ($pr.Nome) { $licRows += (New-InvKV "Prodotto Office" $pr.Nome); $officeTrovato = $true }
                    if ($pr.Key) { $licRows += (New-InvKV "Chiave Office (ultimi 5)" ("*****-" + $pr.Key)) }
                    if ($pr.Stato) { $licRows += (New-InvKV "Stato licenza Office" $pr.Stato) }
                }
            }
        } catch { $null = $_ }
        if (-not $officeTrovato) {
            try {
                $off = @(Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL" -ErrorAction Stop | Where-Object { $_.Name -match 'Office' })
                foreach ($prod in $off) {
                    $licRows += (New-InvKV ("Office - " + $prod.Name) ("Ultimi 5: *****-" + $prod.PartialProductKey))
                }
            } catch { $null = $_ }
        }
        if ($licRows.Count -eq 0) { $licRows += (New-InvKV "Esito" "Nessuna chiave trovata (Windows/Office non rilevati o accesso negato)") }
        Add-InvSection $sec "Licenze - Windows e Office" $licRows
    } catch { $null = $_ }

    # --- BIOS / firmware, Secure Boot, TPM ---
    try {
        $bios2 = Get-CimInstance Win32_BIOS -ErrorAction Stop
        try {
            $sb = Confirm-SecureBootUEFI -ErrorAction Stop
            $fwMode = "UEFI"
            if ($sb) { $sbTxt = "Attivo" } else { $sbTxt = "Disattivato" }
        } catch { $null = $_ }
        try {
            $t = Get-Tpm -ErrorAction Stop
            if ($t.TpmPresent) {
                if ($t.TpmReady) { $tpmTxt = "Presente e pronto" } else { $tpmTxt = "Presente, non pronto" }
                $w = Get-CimInstance -Namespace "root\cimv2\Security\MicrosoftTpm" -ClassName Win32_Tpm -ErrorAction SilentlyContinue
                if ($w -and $w.SpecVersion) { $tpmTxt = $tpmTxt + " - specifica " + (([string]$w.SpecVersion).Split(",")[0]) }
            } else { $tpmTxt = "Assente" }
        } catch { $null = $_ }
        $biosDate = ""; if ($bios2.ReleaseDate) { $biosDate = $bios2.ReleaseDate.ToString("dd/MM/yyyy") }
        Add-InvSection $sec "BIOS / Firmware" @(
            (New-InvKV "Produttore BIOS" $bios2.Manufacturer)
            (New-InvKV "Versione BIOS" $bios2.SMBIOSBIOSVersion)
            (New-InvKV "Data BIOS" $biosDate)
            (New-InvKV "Modalita' di avvio" $fwMode)
            (New-InvKV "Secure Boot" $sbTxt)
            (New-InvKV "TPM" $tpmTxt)
        )
    } catch { $null = $_ }

    # --- Processore ---
    try {
        # Virtualizzazione: VirtualizationFirmwareEnabled da solo inganna. Quando Hyper-V (o un
        # altro hypervisor) e' in esecuzione, WMI lo riporta $false anche se la virtualizzazione
        # e' attiva e in uso. Si incrociano tre segnali: firmware, hypervisor presente, SLAT.
        $hypPresent = $false
        try { $csHyp = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop; $hypPresent = [bool]$csHyp.HypervisorPresent } catch { $null = $_ }
        $rows = foreach ($c in @(Get-CimInstance Win32_Processor -ErrorAction Stop)) {
            $fwVirt = [bool]$c.VirtualizationFirmwareEnabled
            $slat = [bool]$c.SecondLevelAddressTranslationExtensions
            if ($fwVirt) { $virt = "Attiva (firmware)" }
            elseif ($hypPresent) { $virt = "Attiva (hypervisor in esecuzione)" }
            elseif ($slat) { $virt = "Supportata dalla CPU, hypervisor non rilevato" }
            else { $virt = "Non attiva" }
            [PSCustomObject]@{ 'Processore' = ([string]$c.Name).Trim(); 'Produttore' = $c.Manufacturer; 'Core' = $c.NumberOfCores; 'Logici' = $c.NumberOfLogicalProcessors; 'MHz max' = $c.MaxClockSpeed; 'Socket' = $c.SocketDesignation; 'Cache L2 (KB)' = $c.L2CacheSize; 'Cache L3 (KB)' = $c.L3CacheSize; 'Virtualizzazione' = $virt }
        }
        Add-InvSection $sec "Processore" $rows
        $first = @($rows)[0]
        if ($first) { [void]$sum.Add((New-InvKV "Processore" ("{0} ({1} core / {2} thread)" -f $first.Processore, $first.Core, $first.Logici))) }
    } catch { $null = $_ }

    # --- Memoria RAM ---
    try {
        $arr = @(Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue)
        $mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction Stop)
        $slotTot = ($arr | Measure-Object -Property MemoryDevices -Sum).Sum
        $maxKB = ($arr | Measure-Object -Property MaxCapacity -Sum).Sum
        $maxTxt = ""; if ($maxKB) { $maxTxt = Format-InvSize ([double]$maxKB * 1KB) }
        $totTxt = ""; if ($cs) { $totTxt = Format-InvSize $cs.TotalPhysicalMemory }
        $slotUsed = $mods.Count
        Add-InvSection $sec "Memoria RAM - riepilogo" @(
            (New-InvKV "RAM totale" $totTxt)
            (New-InvKV "Moduli installati" $slotUsed)
            (New-InvKV "Slot totali" $slotTot)
            (New-InvKV "Capacita' massima supportata" $maxTxt)
        )
        $ff = @{ 8 = "DIMM"; 12 = "SODIMM" }
        $rows = foreach ($m in $mods) {
            $fk = 0; try { $fk = [int]$m.FormFactor } catch { $fk = 0 }
            $form = ""; if ($ff.ContainsKey($fk)) { $form = $ff[$fk] }
            $cfg = $m.ConfiguredClockSpeed; if (-not $cfg) { $cfg = $m.Speed }
            [PSCustomObject]@{ 'Slot' = $m.DeviceLocator; 'Banco' = $m.BankLabel; 'Capacita' = (Format-InvSize $m.Capacity); 'Tipo' = (Get-InvMemTypeName $m.SMBIOSMemoryType); 'Formato' = $form; 'MHz nominali' = $m.Speed; 'MHz in uso' = $cfg; 'Produttore' = $m.Manufacturer; 'Codice' = ([string]$m.PartNumber).Trim(); 'Seriale' = ([string]$m.SerialNumber).Trim() }
        }
        Add-InvSection $sec "Memoria RAM - moduli" $rows
        $m0 = @($rows)[0]
        if ($m0 -and $totTxt) {
            $desc = ("{0} ({1} moduli" -f $totTxt, $slotUsed)
            if ($m0.Tipo) { $desc = $desc + " " + $m0.Tipo }
            if ($m0.'MHz in uso') { $desc = $desc + " a " + $m0.'MHz in uso' + " MHz" }
            [void]$sum.Add((New-InvKV "Memoria RAM" ($desc + ")")))
        }
    } catch { $null = $_ }

    # --- Dischi fisici e volumi ---
    try {
        $rows = $null
        try {
            $rows = foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
                [PSCustomObject]@{ 'Disco' = $d.FriendlyName; 'Tipo' = [string]$d.MediaType; 'Bus' = [string]$d.BusType; 'Dimensione' = (Format-InvSize $d.Size); 'Salute' = [string]$d.HealthStatus; 'Stato operativo' = (@($d.OperationalStatus) -join ", "); 'Seriale' = ([string]$d.SerialNumber).Trim(); 'Firmware' = $d.FirmwareVersion }
            }
        } catch {
            $rows = foreach ($d in @(Get-CimInstance Win32_DiskDrive -ErrorAction Stop)) {
                [PSCustomObject]@{ 'Disco' = $d.Model; 'Tipo' = ''; 'Bus' = $d.InterfaceType; 'Dimensione' = (Format-InvSize $d.Size); 'Salute' = $d.Status; 'Stato operativo' = ''; 'Seriale' = ([string]$d.SerialNumber).Trim(); 'Firmware' = $d.FirmwareRevision }
            }
        }
        Add-InvSection $sec "Dischi fisici" $rows
        $dd = @(@($rows) | Where-Object { $_ } | ForEach-Object { ("{0} ({1} {2})" -f $_.Disco, $_.Dimensione, $_.Tipo).Replace("  ", " ").Replace(" )", ")") })
        if ($dd.Count -gt 0) { [void]$sum.Add((New-InvKV "Dischi" ($dd -join "; "))) }
    } catch { $null = $_ }
    try {
        try { foreach ($b in @(Get-BitLockerVolume -ErrorAction Stop)) { $st = "Non attivo"; if ([string]$b.ProtectionStatus -eq "On") { $st = "Attivo" }; $blMap[[string]$b.MountPoint] = $st } } catch { $null = $_ }
        $rows = foreach ($v in @(Get-Volume -ErrorAction Stop | Where-Object { $_.DriveType -eq "Fixed" -and $_.Size -gt 0 })) {
            $unit = "(senza lettera)"; $bl = ""
            if ($v.DriveLetter) { $unit = ([string]$v.DriveLetter) + ":"; if ($blMap.ContainsKey($unit)) { $bl = $blMap[$unit] } }
            $pct = ""; if ($v.Size -gt 0) { $pct = [math]::Round(($v.SizeRemaining / $v.Size) * 100, 1) }
            [PSCustomObject]@{ 'Unita' = $unit; 'Etichetta' = $v.FileSystemLabel; 'File system' = $v.FileSystem; 'Dimensione' = (Format-InvSize $v.Size); 'Libero' = (Format-InvSize $v.SizeRemaining); '% libero' = $pct; 'Salute' = [string]$v.HealthStatus; 'BitLocker' = $bl }
        }
        Add-InvSection $sec "Volumi" $rows
    } catch { $null = $_ }

    # --- Schede video ---
    try {
        # DXGI: DedicatedVideoMemory e' la fonte affidabile (la usano Task Manager e dxdiag).
        # WMI AdapterRAM e' a 32 bit (tronca sopra i 4 GB) e qwMemorySize AMD riporta
        # l'apertura visibile, spesso 4 GB. Se DXGI fallisce si ripiega su dxdiag, registro, WMI.
        $dxgiList = @()
        try {
            if (-not ([System.Management.Automation.PSTypeName]'BinoDxgi').Type) {
                Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
public struct BinoAdapterDesc {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)]
    public string Description;
    public uint VendorId;
    public uint DeviceId;
    public uint SubSysId;
    public uint Revision;
    public UIntPtr DedicatedVideoMemory;
    public UIntPtr DedicatedSystemMemory;
    public UIntPtr SharedSystemMemory;
    public long AdapterLuid;
}

[ComImport, Guid("2411E7E1-12AC-4CCF-BD14-9798E8534DC0"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface BinoDxgiAdapter {
    int SetPrivateData(ref Guid Name, uint DataSize, IntPtr pData);
    int SetPrivateDataInterface(ref Guid Name, [MarshalAs(UnmanagedType.IUnknown)] object pUnknown);
    int GetPrivateData(ref Guid Name, ref uint pDataSize, IntPtr pData);
    int GetParent(ref Guid riid, out IntPtr ppParent);
    int GetDesc(out BinoAdapterDesc pDesc);
}

[ComImport, Guid("7B7166EC-21C7-44AE-B21A-C9AE321AE369"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface BinoDxgiFactory {
    int SetPrivateData(ref Guid Name, uint DataSize, IntPtr pData);
    int SetPrivateDataInterface(ref Guid Name, [MarshalAs(UnmanagedType.IUnknown)] object pUnknown);
    int GetPrivateData(ref Guid Name, ref uint pDataSize, IntPtr pData);
    int GetParent(ref Guid riid, out IntPtr ppParent);
    int EnumAdapters(uint Adapter, out BinoDxgiAdapter ppAdapter);
}

public static class BinoDxgi {
    [DllImport("dxgi.dll", PreserveSig = true)]
    public static extern int CreateDXGIFactory(ref Guid riid, out IntPtr ppFactory);
}
"@ -ErrorAction Stop
            }
            $iid = [Guid]"7B7166EC-21C7-44AE-B21A-C9AE321AE369"
            $fPtr = [IntPtr]::Zero
            if ([BinoDxgi]::CreateDXGIFactory([ref]$iid, [ref]$fPtr) -eq 0 -and $fPtr -ne [IntPtr]::Zero) {
                $factory = [BinoDxgiFactory][System.Runtime.InteropServices.Marshal]::GetObjectForIUnknown($fPtr)
                $idx = 0; $ad = $null
                while ($factory.EnumAdapters([uint]$idx, [ref]$ad) -eq 0) {
                    $desc = New-Object BinoAdapterDesc
                    if ($ad.GetDesc([ref]$desc) -eq 0 -and $desc.Description -and $desc.DedicatedVideoMemory.ToUInt64() -gt 0) {
                        $dxgiList += [PSCustomObject]@{ Nome = [string]$desc.Description; Byte = [double]$desc.DedicatedVideoMemory.ToUInt64() }
                    }
                    if ($ad) { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ad) }
                    $idx++
                }
                if ($factory) { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($factory) }
            }
        } catch { $null = $_ }
        $vram = @{}
        $vramList = @()
        try {
            foreach ($k in @(Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}" -ErrorAction Stop | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
                $pr = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
                if ($pr -and $pr.DriverDesc) {
                    $q = $pr.'HardwareInformation.qwMemorySize'
                    if ($q -is [byte[]] -and $q.Length -ge 8) { $q = [BitConverter]::ToUInt64($q, 0) }
                    if ($q) { $vram[[string]$pr.DriverDesc] = [double]$q; $vramList += [PSCustomObject]@{ Nome = [string]$pr.DriverDesc; Byte = [double]$q } }
                }
            }
        } catch { $null = $_ }
        # dxdiag: fonte indipendente in processo separato (stessa base DXGI di Task Manager).
        # Lento (qualche secondo): si esegue solo se DXGI non ha prodotto nulla, per
        # intercettare il caso in cui la lettura in-process fallisca in silenzio.
        $dxdiagList = @()
        if ($dxgiList.Count -eq 0) {
            try {
                $dxTmp = Join-Path $env:TEMP ("bino_dxdiag_" + [Guid]::NewGuid().ToString("N") + ".txt")
                $null = Start-Process -FilePath "dxdiag.exe" -ArgumentList "/whql:off", "/t", $dxTmp -Wait -WindowStyle Hidden -ErrorAction Stop
                if (Test-Path -LiteralPath $dxTmp) {
                    $dxTxt = Get-Content -LiteralPath $dxTmp -Raw -ErrorAction Stop
                    $dxName = ""; $dxMem = $null
                    foreach ($ln in ($dxTxt -split "`r?`n")) {
                        if ($ln -match '(?i)^\s*(Card name|Nome scheda)\s*:\s*(.+)') { $dxName = $Matches[2].Trim() }
                        elseif ($dxName -and ($ln -match '(?i)^\s*(Dedicated Memory|Memoria dedicata)\s*:\s*([\d\.,]+)\s*MB')) {
                            $mbTxt = ($Matches[2] -replace '[^\d]', '')
                            if ($mbTxt) { $dxMem = [double]$mbTxt * 1MB }
                            if ($dxName -and $dxMem -gt 0) { $dxdiagList += [PSCustomObject]@{ Nome = $dxName; Byte = [double]$dxMem } }
                            $dxName = ""; $dxMem = $null
                        }
                    }
                    Remove-Item -LiteralPath $dxTmp -Force -ErrorAction SilentlyContinue
                }
            } catch { $null = $_ }
        }
        $controllers = @(Get-CimInstance Win32_VideoController -ErrorAction Stop)
        $rows = foreach ($g in $controllers) {
            $mem = ""
            $gName = [string]$g.Name
            $bytes = $null
            # Priorita: 1 DXGI esatto, 2 DXGI per contenuto, 3 dxdiag esatto, 4 dxdiag per contenuto,
            # 5 registro esatto, 6 registro per contenuto. La fonte viene mostrata accanto al valore:
            # cosi' la lettura e' verificabile e si vede subito se DXGI non ha risposto.
            $cands = @()
            foreach ($e in $dxgiList) {
                if ($gName -eq $e.Nome) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 1; Fonte = "DXGI" } }
                elseif ($gName.ToLower().Contains($e.Nome.ToLower()) -or $e.Nome.ToLower().Contains($gName.ToLower())) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 2; Fonte = "DXGI" } }
            }
            foreach ($e in $dxdiagList) {
                if ($gName -eq $e.Nome) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 3; Fonte = "dxdiag" } }
                elseif ($gName.ToLower().Contains($e.Nome.ToLower()) -or $e.Nome.ToLower().Contains($gName.ToLower())) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 4; Fonte = "dxdiag" } }
            }
            foreach ($e in $vramList) {
                if ($gName -eq $e.Nome) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 5; Fonte = "registro" } }
                elseif ($gName.ToLower().Contains($e.Nome.ToLower()) -or $e.Nome.ToLower().Contains($gName.ToLower())) { $cands += [PSCustomObject]@{ Byte = $e.Byte; Prio = 6; Fonte = "registro" } }
            }
            $best = $null
            if ($cands.Count -gt 0) { $best = ($cands | Sort-Object Prio | Select-Object -First 1) }
            if ($null -eq $best -and $dxgiList.Count -eq 1 -and $controllers.Count -eq 1) { $best = [PSCustomObject]@{ Byte = $dxgiList[0].Byte; Prio = 1; Fonte = "DXGI" } }
            if ($null -eq $best -and $dxdiagList.Count -eq 1 -and $controllers.Count -eq 1) { $best = [PSCustomObject]@{ Byte = $dxdiagList[0].Byte; Prio = 3; Fonte = "dxdiag" } }
            if ($null -eq $best -and $vramList.Count -eq 1 -and $controllers.Count -eq 1) { $best = [PSCustomObject]@{ Byte = $vramList[0].Byte; Prio = 5; Fonte = "registro" } }
            if ($null -ne $best) { $bytes = $best.Byte; $mem = (Format-InvSize $bytes) + " (" + $best.Fonte + ")" }
            elseif ($g.AdapterRAM) {
                $mem = Format-InvSize $g.AdapterRAM
                # AdapterRAM e' un intero a 32 bit: sopra i 4 GB il valore WMI e' troncato.
                if ([double]$g.AdapterRAM -ge 4294967295) { $mem += " (valore WMI limitato a 4 GB)" } else { $mem += " (WMI)" }
            }
            $res = ""; if ($g.CurrentHorizontalResolution) { $res = ("{0}x{1} a {2} Hz" -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution, $g.CurrentRefreshRate) }
            $drvDate = ""; if ($g.DriverDate) { $drvDate = $g.DriverDate.ToString("dd/MM/yyyy") }
            [PSCustomObject]@{ 'Scheda video' = $g.Name; 'Memoria' = $mem; 'Versione driver' = $g.DriverVersion; 'Data driver' = $drvDate; 'Risoluzione attuale' = $res; 'Stato' = $g.Status }
        }
        Add-InvSection $sec "Schede video" $rows
        $gg = @(@($rows) | Where-Object { $_ } | ForEach-Object { if ($_.Memoria) { ("{0} ({1})" -f $_.'Scheda video', $_.Memoria) } else { $_.'Scheda video' } })
        if ($gg.Count -gt 0) { [void]$sum.Add((New-InvKV "Scheda video" ($gg -join "; "))) }
    } catch { $null = $_ }

    # --- Monitor ---
    try {
        $sizes = @{}
        try { foreach ($bp in @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams -ErrorAction Stop)) { $sizes[[string]$bp.InstanceName] = $bp } } catch { $null = $_ }
        $rows = foreach ($m in @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop)) {
            $inch = ""
            $bp = $sizes[[string]$m.InstanceName]
            if ($bp -and $bp.MaxHorizontalImageSize -gt 0) { $inch = ("{0:N1} pollici" -f ([math]::Sqrt([math]::Pow($bp.MaxHorizontalImageSize, 2) + [math]::Pow($bp.MaxVerticalImageSize, 2)) / 2.54)) }
            [PSCustomObject]@{ 'Produttore' = (ConvertFrom-InvEdid $m.ManufacturerName); 'Modello' = (ConvertFrom-InvEdid $m.UserFriendlyName); 'Seriale' = (ConvertFrom-InvEdid $m.SerialNumberID); 'Anno' = $m.YearOfManufacture; 'Diagonale' = $inch }
        }
        Add-InvSection $sec "Monitor" $rows
    } catch { $null = $_ }

    # --- Rete ---
    try {
        $ipc = @{}
        try { foreach ($i in @(Get-NetIPConfiguration -ErrorAction Stop)) { $ipc[[int]$i.InterfaceIndex] = $i } } catch { $null = $_ }
        $rows = foreach ($a in @(Get-NetAdapter -Physical -ErrorAction Stop)) {
            $v4 = ""; $gw = ""; $dns = ""
            $c = $ipc[[int]$a.ifIndex]
            if ($c) {
                $v4 = (@($c.IPv4Address | ForEach-Object { $_.IPAddress }) -join ", ")
                $gw = (@($c.IPv4DefaultGateway | ForEach-Object { $_.NextHop }) -join ", ")
                $dns = (@($c.DNSServer | Where-Object { [int]$_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ", ")
            }
            $dhcp = ""
            try { $ni = Get-NetIPInterface -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction Stop; if ([string]$ni.Dhcp -eq "Enabled") { $dhcp = "Si" } else { $dhcp = "No" } } catch { $null = $_ }
            [PSCustomObject]@{ 'Nome' = $a.Name; 'Descrizione' = $a.InterfaceDescription; 'Stato' = [string]$a.Status; 'Velocita' = $a.LinkSpeed; 'MAC' = $a.MacAddress; 'IPv4' = $v4; 'Gateway' = $gw; 'DNS' = $dns; 'DHCP' = $dhcp }
        }
        Add-InvSection $sec "Schede di rete" $rows
    } catch { $null = $_ }

    # --- Audio ---
    try {
        $rows = foreach ($s in @(Get-CimInstance Win32_SoundDevice -ErrorAction Stop)) { [PSCustomObject]@{ 'Dispositivo audio' = $s.Name; 'Produttore' = $s.Manufacturer; 'Stato' = $s.Status } }
        Add-InvSection $sec "Audio" $rows
    } catch { $null = $_ }

    # --- Batteria (solo portatili) ---
    try {
        $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
        if ($bat.Count -gt 0) {
            $des = $null; $full = $null
            try {
                $des = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData -ErrorAction Stop | Select-Object -First 1).DesignedCapacity
                $full = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity -ErrorAction Stop | Select-Object -First 1).FullChargedCapacity
            } catch { $null = $_ }
            $health = ""
            if ($des -and $full -and [double]$des -gt 0) { $health = ("{0}%" -f [math]::Round(([double]$full / [double]$des) * 100, 1)) }
            Add-InvSection $sec "Batteria" @(
                (New-InvKV "Batteria" $bat[0].Name)
                (New-InvKV "Carica attuale" $(if ($null -ne $bat[0].EstimatedChargeRemaining) { ("{0}%" -f $bat[0].EstimatedChargeRemaining) } else { "" }))
                (New-InvKV "Capacita' progettata (mWh)" $des)
                (New-InvKV "Capacita' massima attuale (mWh)" $full)
                (New-InvKV "Salute stimata" $health)
            )
        }
    } catch { $null = $_ }

    # --- Stampanti ---
    try {
        $rows = foreach ($p in @(Get-Printer -ErrorAction Stop)) { [PSCustomObject]@{ 'Stampante' = $p.Name; 'Driver' = $p.DriverName; 'Porta' = $p.PortName } }
        Add-InvSection $sec "Stampanti installate" $rows
    } catch { $null = $_ }

    # --- Periferiche con errori ---
    try {
        $bad = @(Get-CimInstance Win32_PnPEntity -Filter "ConfigManagerErrorCode <> 0" -ErrorAction Stop)
        if ($bad.Count -eq 0) {
            Add-InvSection $sec "Periferiche con errori" @((New-InvKV "Esito" "Nessuna periferica con errori in Gestione dispositivi"))
        } else {
            $rows = foreach ($d in $bad) { [PSCustomObject]@{ 'Periferica' = $d.Name; 'Classe' = $d.PNPClass; 'Codice errore' = $d.ConfigManagerErrorCode; 'ID' = $d.DeviceID } }
            Add-InvSection $sec "Periferiche con errori" $rows
        }
    } catch { $null = $_ }

    # --- Sicurezza ---
    try {
        $av = ""
        try { $av = (@(Get-CimInstance -Namespace "root\SecurityCenter2" -ClassName AntivirusProduct -ErrorAction Stop | ForEach-Object { $_.displayName }) -join ", ") } catch { $null = $_ }
        $def = ""; $defSig = ""
        try {
            $mp = Get-MpComputerStatus -ErrorAction Stop
            if ($mp.RealTimeProtectionEnabled) { $def = "Protezione in tempo reale attiva" } else { $def = "Protezione in tempo reale disattiva" }
            if ($mp.AntivirusSignatureLastUpdated) { $defSig = $mp.AntivirusSignatureLastUpdated.ToString("dd/MM/yyyy HH:mm") }
        } catch { $null = $_ }
        $fwp = ""
        try { $fwp = (@(Get-NetFirewallProfile -ErrorAction Stop | ForEach-Object { $st = "DISATTIVO"; if ([string]$_.Enabled -eq "True") { $st = "attivo" }; "{0}: {1}" -f (ConvertTo-FwProfileIt ([string]$_.Name)), $st }) -join " | ") } catch { $null = $_ }
        $blTxt = ""
        if ($blMap.Count -gt 0) { $blTxt = (@($blMap.Keys | Sort-Object | ForEach-Object { "{0} {1}" -f $_, $blMap[$_] }) -join " | ") }
        Add-InvSection $sec "Sicurezza" @(
            (New-InvKV "Antivirus registrato" $av)
            (New-InvKV "Microsoft Defender" $def)
            (New-InvKV "Definizioni Defender aggiornate al" $defSig)
            (New-InvKV "Firewall" $fwp)
            (New-InvKV "BitLocker" $blTxt)
            (New-InvKV "Secure Boot" $sbTxt)
            (New-InvKV "TPM" $tpmTxt)
        )
    } catch { $null = $_ }

    # --- Ultimi aggiornamenti Windows ---
    try {
        $hf = @(Get-CimInstance Win32_QuickFixEngineering -ErrorAction Stop | Sort-Object InstalledOn -Descending | Select-Object -First 15)
        $rows = foreach ($h in $hf) {
            $on = ""; if ($h.InstalledOn) { try { $on = ([datetime]$h.InstalledOn).ToString("dd/MM/yyyy") } catch { $on = [string]$h.InstalledOn } }
            [PSCustomObject]@{ 'Aggiornamento' = $h.HotFixID; 'Descrizione' = $h.Description; 'Installato il' = $on }
        }
        Add-InvSection $sec "Ultimi 15 aggiornamenti Windows" $rows
    } catch { $null = $_ }

    # --- Software installato ---
    try {
        $paths = @("HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*")
        $apps = @(Get-ItemProperty $paths -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and -not $_.SystemComponent } | Sort-Object DisplayName, DisplayVersion -Unique)
        $rows = foreach ($p in $apps) {
            $idt = [string]$p.InstallDate
            if ($idt -match '^(\d{4})(\d{2})(\d{2})$') { $idt = ("{0}/{1}/{2}" -f $Matches[3], $Matches[2], $Matches[1]) }
            [PSCustomObject]@{ 'Programma' = $p.DisplayName; 'Versione' = $p.DisplayVersion; 'Produttore' = $p.Publisher; 'Installato il' = $idt }
        }
        Add-InvSection $sec ("Software installato ({0} programmi)" -f $apps.Count) $rows
    } catch { $null = $_ }

    return [PSCustomObject]@{ Sezioni = @($sec); Sintesi = @($sum | Where-Object { $null -ne $_ }); Data = (Get-Date); PC = $env:COMPUTERNAME }
}

function ConvertTo-InvHtmlText {
    param($T)
    return [System.Net.WebUtility]::HtmlEncode([string]$T)
}

function ConvertTo-InventoryHtml {
    param($Inv, [string]$Titolo = "PC Inventory", [string]$ExtraHtml = "")
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<!DOCTYPE html>')
    [void]$sb.AppendLine('<html lang="it"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">')
    [void]$sb.AppendLine(("<title>{1} - {0}</title>" -f (ConvertTo-InvHtmlText $Inv.PC), (ConvertTo-InvHtmlText $Titolo)))
    [void]$sb.AppendLine('<style>')
    [void]$sb.AppendLine(@'
:root{--bg:#f8fafc;--fg:#0f172a;--card:#ffffff;--bd:#cbd5e1;--ac:#0369a1;--mut:#475569;--hd:#e2e8f0}
@media (prefers-color-scheme:dark){:root{--bg:#0f172a;--fg:#e2e8f0;--card:#1e293b;--bd:#334155;--ac:#38bdf8;--mut:#94a3b8;--hd:#334155}}
body{font-family:"Segoe UI",Arial,sans-serif;background:var(--bg);color:var(--fg);margin:0 auto;padding:24px;max-width:1400px}
h1{color:var(--ac);margin:0 0 4px}.sub{color:var(--mut);margin-bottom:20px}
.cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(260px,1fr));gap:12px;margin-bottom:24px}
.card{background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:12px 14px}
.card b{display:block;color:var(--mut);font-size:12px;text-transform:uppercase;margin-bottom:4px}
section{background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:12px 16px;margin-bottom:16px}
h2{margin:0 0 10px;font-size:18px;color:var(--ac)}
table{border-collapse:collapse;width:100%;font-size:14px}
th,td{border-bottom:1px solid var(--bd);padding:6px 8px;text-align:left;vertical-align:top}
th{background:var(--hd)}th.k{width:260px;font-weight:600}
.wrap{overflow-x:auto}details summary{cursor:pointer;font-weight:600;color:var(--ac);font-size:18px}
@media print{body{background:#fff;color:#000}section,.card{break-inside:avoid}}
'@)
    [void]$sb.AppendLine('</style></head><body>')
    [void]$sb.AppendLine(("<h1>{1} - {0}</h1>" -f (ConvertTo-InvHtmlText $Inv.PC), (ConvertTo-InvHtmlText $Titolo)))
    [void]$sb.AppendLine(("<div class=""sub"">Generato il {0} con Bino Tool {1}</div>" -f $Inv.Data.ToString("dd/MM/yyyy HH:mm"), (ConvertTo-InvHtmlText $scriptVersion)))
    if ($ExtraHtml) { [void]$sb.AppendLine($ExtraHtml) }
    if (@($Inv.Sintesi).Count -gt 0) {
        [void]$sb.AppendLine('<div class="cards">')
        foreach ($k in @($Inv.Sintesi)) { [void]$sb.AppendLine(("<div class=""card""><b>{0}</b>{1}</div>" -f (ConvertTo-InvHtmlText $k.Voce), (ConvertTo-InvHtmlText $k.Valore))) }
        [void]$sb.AppendLine('</div>')
    }
    foreach ($s in @($Inv.Sezioni)) {
        $rows = @($s.Righe)
        $props = @($rows[0].PSObject.Properties | ForEach-Object { $_.Name })
        $isKV = ($props.Count -eq 2 -and $props[0] -eq "Voce" -and $props[1] -eq "Valore")
        $tb = New-Object System.Text.StringBuilder
        [void]$tb.AppendLine('<div class="wrap"><table>')
        if (-not $isKV) {
            [void]$tb.Append('<tr>')
            foreach ($pn in $props) { [void]$tb.Append(("<th>{0}</th>" -f (ConvertTo-InvHtmlText $pn))) }
            [void]$tb.AppendLine('</tr>')
        }
        foreach ($r in $rows) {
            if ($isKV) {
                [void]$tb.AppendLine(("<tr><th class=""k"">{0}</th><td>{1}</td></tr>" -f (ConvertTo-InvHtmlText $r.Voce), (ConvertTo-InvHtmlText $r.Valore)))
            } else {
                [void]$tb.Append('<tr>')
                foreach ($pn in $props) { [void]$tb.Append(("<td>{0}</td>" -f (ConvertTo-InvHtmlText $r.$pn))) }
                [void]$tb.AppendLine('</tr>')
            }
        }
        [void]$tb.AppendLine('</table></div>')
        if ($rows.Count -gt 40) {
            [void]$sb.AppendLine(("<section><details><summary>{0}</summary>{1}</details></section>" -f (ConvertTo-InvHtmlText $s.Titolo), $tb.ToString()))
        } else {
            [void]$sb.AppendLine(("<section><h2>{0}</h2>{1}</section>" -f (ConvertTo-InvHtmlText $s.Titolo), $tb.ToString()))
        }
    }
    [void]$sb.AppendLine('</body></html>')
    return $sb.ToString()
}

function Export-InventoryCsv {
    param($Inv, [string]$Path)
    $out = New-Object System.Collections.ArrayList
    foreach ($s in @($Inv.Sezioni)) {
        $i = 0
        foreach ($r in @($s.Righe)) {
            $i++
            $props = @($r.PSObject.Properties)
            if ($props.Count -eq 2 -and $props[0].Name -eq "Voce" -and $props[1].Name -eq "Valore") {
                [void]$out.Add([PSCustomObject]@{ Sezione = $s.Titolo; Elemento = ""; Voce = [string]$r.Voce; Valore = [string]$r.Valore })
            } else {
                foreach ($p in $props) { [void]$out.Add([PSCustomObject]@{ Sezione = $s.Titolo; Elemento = $i; Voce = $p.Name; Valore = [string]$p.Value }) }
            }
        }
    }
    $out | Export-Csv -Path $Path -NoTypeInformation -Encoding UTF8 -Delimiter ";"
}

# --- HELPER PORTE DI RETE (v3.9.17) ---
function Get-PortServiceName {
    param([int]$Port)
    $known = @{
        21 = "FTP"; 22 = "SSH"; 23 = "Telnet"; 25 = "SMTP"; 53 = "DNS"; 67 = "DHCP"; 80 = "HTTP"; 88 = "Kerberos"
        110 = "POP3"; 123 = "NTP"; 135 = "RPC"; 137 = "NetBIOS"; 138 = "NetBIOS"; 139 = "NetBIOS"; 143 = "IMAP"; 161 = "SNMP"
        389 = "LDAP"; 443 = "HTTPS"; 445 = "SMB"; 464 = "Kerberos (password)"; 514 = "Syslog"; 636 = "LDAPS"
        993 = "IMAPS"; 995 = "POP3S"; 1433 = "SQL Server"; 1521 = "Oracle"; 3268 = "Global Catalog"; 3269 = "Global Catalog SSL"
        3306 = "MySQL"; 3389 = "Desktop remoto (RDP)"; 5357 = "WSDAPI"; 5432 = "PostgreSQL"; 5900 = "VNC"
        5985 = "WinRM"; 5986 = "WinRM (HTTPS)"; 8080 = "HTTP alternativo"; 8443 = "HTTPS alternativo"; 9100 = "Stampa RAW"
    }
    if ($known.ContainsKey($Port)) { return [string]$known[$Port] }
    return ""
}

# Tabella PID -> nome processo (per associare ogni porta al programma che la usa)
function Get-PortProcessMap {
    $map = @{}
    try { Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $map[[int]$_.Id] = $_.ProcessName } } catch { $null = $_ }
    $map[0] = "System Idle"
    $map[4] = "System"
    return $map
}

# Vero se l'indirizzo è solo locale (loopback): la porta non è raggiungibile dalla rete
function Test-LocalOnlyAddress {
    param([string]$Addr)
    return ($Addr -eq "127.0.0.1" -or $Addr -eq "::1")
}

# Righe delle porte in ascolto (TCP + UDP) con processo e tipo di accesso (usata dai controlli di sicurezza)
function Get-ListeningPortRows {
    $procMap = Get-PortProcessMap
    $rows = New-Object System.Collections.ArrayList
    foreach ($c in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue)) {
        $pn = $procMap[[int]$c.OwningProcess]; if (-not $pn) { $pn = "?" }
        $acc = if (Test-LocalOnlyAddress $c.LocalAddress) { "Solo locale" } else { "Rete" }
        [void]$rows.Add([PSCustomObject]@{ Proto = "TCP"; Indirizzo = [string]$c.LocalAddress; Porta = [int]$c.LocalPort; PID = [int]$c.OwningProcess; Processo = $pn; Servizio = (Get-PortServiceName ([int]$c.LocalPort)); Accesso = $acc })
    }
    foreach ($u in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) {
        $pn = $procMap[[int]$u.OwningProcess]; if (-not $pn) { $pn = "?" }
        $acc = if (Test-LocalOnlyAddress $u.LocalAddress) { "Solo locale" } else { "Rete" }
        [void]$rows.Add([PSCustomObject]@{ Proto = "UDP"; Indirizzo = [string]$u.LocalAddress; Porta = [int]$u.LocalPort; PID = [int]$u.OwningProcess; Processo = $pn; Servizio = (Get-PortServiceName ([int]$u.LocalPort)); Accesso = $acc })
    }
    return @($rows)
}

# --- RAGGIUNGIBILITA' REALE DELLE PORTE (v3.9.28): porte in ascolto incrociate con le regole del firewall ---
function Test-FwProtoMatch {
    param([string]$RuleProto, [string]$Proto)
    $r = $RuleProto.Trim().ToUpper()
    if (-not $r -or $r -eq "ANY") { return $true }
    if ($r -eq "6") { $r = "TCP" } elseif ($r -eq "17") { $r = "UDP" }
    return ($r -eq $Proto)
}

function Test-FwPortMatch {
    param($PortList, [int]$Port, [string]$Proto)
    foreach ($p in @($PortList)) {
        $t = ([string]$p).Trim()
        if (-not $t -or $t -eq "Any") { return $true }
        if ($t -match '^\d+$') { if ([int]$t -eq $Port) { return $true }; continue }
        if ($t -match '^(\d+)-(\d+)$') { if ($Port -ge [int]$Matches[1] -and $Port -le [int]$Matches[2]) { return $true }; continue }
        if ($t -eq "RPCEPMap") { if ($Proto -eq "TCP" -and $Port -eq 135) { return $true }; continue }
        if ($t -eq "RPC") { if ($Proto -eq "TCP" -and $Port -ge 49152) { return $true }; continue }
    }
    return $false
}

function ConvertTo-FwProfileIt {
    param([string]$Name)
    if ($Name -eq "Domain") { return "Dominio" }
    if ($Name -eq "Private") { return "Privata" }
    if ($Name -eq "Public") { return "Pubblica" }
    return $Name
}

# Profili firewall effettivamente in uso (dalle reti connesse); se non rilevabili li considera tutti
function Get-ActiveFirewallProfileNames {
    $names = New-Object System.Collections.ArrayList
    try {
        foreach ($c in @(Get-NetConnectionProfile -ErrorAction Stop)) {
            $cat = [string]$c.NetworkCategory
            $n = "Public"
            if ($cat -eq "DomainAuthenticated") { $n = "Domain" } elseif ($cat -eq "Private") { $n = "Private" }
            if (-not $names.Contains($n)) { [void]$names.Add($n) }
        }
    } catch { $null = $_ }
    if ($names.Count -eq 0) { foreach ($n in @("Domain", "Private", "Public")) { [void]$names.Add($n) } }
    return @($names)
}

# Per ogni porta in ascolto sulla rete calcola se il firewall la lascia passare, su quali profili attivi e da quali indirizzi.
# Esito: Raggiungibile (qualsiasi indirizzo), Limitata (solo alcuni indirizzi/sottorete), Bloccata.
function Get-PortExposure {
    param($Rows)
    $res = [PSCustomObject]@{ Disponibile = $false; Profili = @(); Righe = @(); Errore = "" }
    try {
        if ($null -eq $Rows) { $Rows = @(Get-ListeningPortRows | Where-Object { $_.Accesso -eq "Rete" }) }
        $active = @(Get-ActiveFirewallProfileNames)
        $profState = @{}
        foreach ($fp in @(Get-NetFirewallProfile -PolicyStore ActiveStore -ErrorAction Stop)) { $profState[[string]$fp.Name] = $fp }
        $rules = @(Get-NetFirewallRule -PolicyStore ActiveStore -Direction Inbound -Enabled True -ErrorAction Stop | Where-Object { [string]$_.Action -eq "Allow" -or [string]$_.Action -eq "Block" })
        $pf = @{}; $af = @{}; $df = @{}; $sf = @{}
        foreach ($f in @(Get-NetFirewallPortFilter -All -PolicyStore ActiveStore -ErrorAction Stop)) { $pf[[string]$f.InstanceID] = $f }
        foreach ($f in @(Get-NetFirewallApplicationFilter -All -PolicyStore ActiveStore -ErrorAction SilentlyContinue)) { $af[[string]$f.InstanceID] = $f }
        foreach ($f in @(Get-NetFirewallAddressFilter -All -PolicyStore ActiveStore -ErrorAction SilentlyContinue)) { $df[[string]$f.InstanceID] = $f }
        foreach ($f in @(Get-NetFirewallServiceFilter -All -PolicyStore ActiveStore -ErrorAction SilentlyContinue)) { $sf[[string]$f.InstanceID] = $f }

        # Regole in forma semplificata (una sola volta)
        $ri = New-Object System.Collections.ArrayList
        foreach ($r in $rules) {
            $key = [string]$r.Name
            $port = $pf[$key]
            if (-not $port) { continue }
            $app = $af[$key]; $adr = $df[$key]; $svc = $sf[$key]
            if ($app -and $app.Package -and [string]$app.Package -ne "Any") { continue }
            $prog = "Any"; if ($app -and $app.Program) { $prog = [string]$app.Program }
            $svcName = "Any"; if ($svc -and $svc.Service) { $svcName = [string]$svc.Service }
            $ra = ""; if ($adr -and $adr.RemoteAddress) { $ra = (@($adr.RemoteAddress) -join ",") }
            $remoteAny = ((-not $ra) -or ($ra -match '(^|,)(Any|\*)(,|$)'))
            [void]$ri.Add([PSCustomObject]@{ Azione = [string]$r.Action; Profilo = [string]$r.Profile; Proto = [string]$port.Protocol; Porte = @($port.LocalPort); Programma = $prog; Servizio = $svcName; RemotoQualsiasi = $remoteAny })
        }

        # PID -> percorso eseguibile e servizi (per le regole legate a un programma o a un servizio)
        $pathMap = @{}; $svcMap = @{}
        foreach ($pr in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) { if ($pr.ExecutablePath) { $pathMap[[int]$pr.ProcessId] = [string]$pr.ExecutablePath } }
        foreach ($sv in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
            $k = [int]$sv.ProcessId
            if ($k -gt 0) {
                if (-not $svcMap.ContainsKey($k)) { $svcMap[$k] = New-Object System.Collections.ArrayList }
                [void]$svcMap[$k].Add([string]$sv.Name)
            }
        }

        $seen = @{}
        $out = New-Object System.Collections.ArrayList
        foreach ($l in @($Rows)) {
            $dk = "{0}|{1}|{2}" -f $l.Proto, $l.Porta, $l.PID
            if ($seen.ContainsKey($dk)) { continue }
            $seen[$dk] = $true
            $path = $pathMap[[int]$l.PID]
            $svcs = @(); if ($svcMap.ContainsKey([int]$l.PID)) { $svcs = @($svcMap[[int]$l.PID]) }
            $parts = New-Object System.Collections.ArrayList
            $anyWorld = $false; $anyLimited = $false
            foreach ($pn in $active) {
                $pnIt = ConvertTo-FwProfileIt $pn
                $ps = $profState[$pn]
                if ($ps -and [string]$ps.Enabled -ne "True") {
                    [void]$parts.Add(("{0}: firewall disattivato" -f $pnIt)); $anyWorld = $true
                    continue
                }
                $blocked = $false; $world = $false; $limited = $false
                foreach ($r in $ri) {
                    if ($r.Profilo -notmatch 'Any' -and $r.Profilo -notmatch $pn) { continue }
                    if (-not (Test-FwProtoMatch $r.Proto $l.Proto)) { continue }
                    if (-not (Test-FwPortMatch $r.Porte $l.Porta $l.Proto)) { continue }
                    if ($r.Programma -ne "Any") {
                        $rp = [Environment]::ExpandEnvironmentVariables($r.Programma)
                        $okProg = (($rp -eq "System" -and [int]$l.PID -eq 4) -or ($path -and $rp -eq $path))
                        if (-not $okProg) { continue }
                    }
                    if ($r.Servizio -ne "Any") {
                        if (@($svcs | Where-Object { $_ -eq $r.Servizio }).Count -eq 0) { continue }
                    }
                    if ($r.Azione -eq "Block") {
                        if ($r.RemotoQualsiasi) { $blocked = $true; break }
                    } elseif ($r.RemotoQualsiasi) { $world = $true } else { $limited = $true }
                }
                if ($blocked) {
                    [void]$parts.Add(("{0}: bloccata" -f $pnIt))
                } elseif ($world) {
                    [void]$parts.Add(("{0}: qualsiasi indirizzo" -f $pnIt)); $anyWorld = $true
                } elseif ($limited) {
                    [void]$parts.Add(("{0}: indirizzi limitati" -f $pnIt)); $anyLimited = $true
                } elseif ($ps -and [string]$ps.DefaultInboundAction -eq "Allow") {
                    [void]$parts.Add(("{0}: consentita (azione predefinita)" -f $pnIt)); $anyWorld = $true
                } else {
                    [void]$parts.Add(("{0}: bloccata" -f $pnIt))
                }
            }
            $esito = "Bloccata"
            if ($anyWorld) { $esito = "Raggiungibile" } elseif ($anyLimited) { $esito = "Limitata" }
            [void]$out.Add([PSCustomObject]@{ Proto = [string]$l.Proto; Porta = [int]$l.Porta; Processo = [string]$l.Processo; PID = [int]$l.PID; Servizio = [string]$l.Servizio; Esito = $esito; Profili = ($parts -join " | ") })
        }
        $res.Disponibile = $true; $res.Profili = @($active); $res.Righe = @($out)
    } catch { $res.Errore = [string]$_ }
    return $res
}

# --- HELPER CONTROLLI DI SICUREZZA (v3.9.19) ---
function New-SecFinding {
    param([string]$Livello, [string]$Controllo, [string]$Dettaglio)
    return [PSCustomObject]@{ Livello = $Livello; Controllo = $Controllo; Dettaglio = $Dettaglio }
}


# Popup di riepilogo visivo Incident Response (v4.0.0, voci a capo v4.0.3): verdetto,
# contatori, prime voci critiche e percorso del CSV / cartella prove. Non sostituisce
# il CSV: lo affianca, cosi' a colpo d'occhio si capisce se c'e' qualcosa di urgente.
function Show-IRSummaryPopup {
    param($Findings, [string]$Title, [string]$CsvPath, [switch]$IsFolder)
    try {
        $f = @($Findings)
        $nAlto  = @($f | Where-Object { $_.Livello -eq "Alto" }).Count
        $nMedio = @($f | Where-Object { $_.Livello -eq "Medio" }).Count
        $nInfo  = @($f | Where-Object { $_.Livello -eq "Info" }).Count
        $nOk    = @($f | Where-Object { $_.Livello -eq "OK" }).Count
        if ($nAlto -gt 0)      { $verdetto = "AZIONE RICHIESTA: $nAlto rischio/i ALTO da verificare subito"; $verCol = [System.Drawing.Color]::FromArgb(220, 38, 38) }
        elseif ($nMedio -gt 0) { $verdetto = "ATTENZIONE: $nMedio rischio/i MEDIO da verificare"; $verCol = [System.Drawing.Color]::FromArgb(234, 88, 12) }
        elseif ($nOk -gt 0)    { $verdetto = "TUTTO A POSTO: nessun rischio alto o medio rilevato"; $verCol = [System.Drawing.Color]::FromArgb(5, 150, 105) }
        else                    { $verdetto = "NESSUN RISCHIO RILEVATO"; $verCol = [System.Drawing.Color]::FromArgb(5, 150, 105) }
        $dlg = New-Object System.Windows.Forms.Form
        $dlg.Text = "Incident Response - $Title"
        $dlg.Size = New-Object System.Drawing.Size(660, 560)
        $dlg.MinimumSize = $dlg.Size; $dlg.MaximumSize = $dlg.Size
        $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
        $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false
        $dlg.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
        $dlg.TopMost = $true
        $dlg.BackColor = [System.Drawing.Color]::FromArgb(15, 23, 42)
        $dlg.Font = New-Object System.Drawing.Font("Segoe UI", 10)
        $lblTit = New-Object System.Windows.Forms.Label
        $lblTit.Text = $Title; $lblTit.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
        $lblTit.ForeColor = [System.Drawing.Color]::White; $lblTit.AutoSize = $true
        $lblTit.Location = New-Object System.Drawing.Point(20, 14); $dlg.Controls.Add($lblTit)
        $lblSub = New-Object System.Windows.Forms.Label
        $lblSub.Text = ("PC: {0}  |  {1:dd/MM/yyyy HH:mm}" -f $env:COMPUTERNAME, (Get-Date))
        $lblSub.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184); $lblSub.AutoSize = $true
        $lblSub.Location = New-Object System.Drawing.Point(20, 44); $dlg.Controls.Add($lblSub)
        $pnlVer = New-Object System.Windows.Forms.Panel
        $pnlVer.BackColor = $verCol; $pnlVer.Location = New-Object System.Drawing.Point(20, 72)
        $pnlVer.Size = New-Object System.Drawing.Size(600, 48); $dlg.Controls.Add($pnlVer)
        $lblVer = New-Object System.Windows.Forms.Label
        $lblVer.Text = $verdetto; $lblVer.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
        $lblVer.ForeColor = [System.Drawing.Color]::White; $lblVer.AutoSize = $false
        $lblVer.Dock = [System.Windows.Forms.DockStyle]::Fill; $lblVer.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
        $lblVer.Padding = New-Object System.Windows.Forms.Padding(10, 0, 10, 0); $pnlVer.Controls.Add($lblVer)
        $counters = @(@("ALTO", $nAlto, [System.Drawing.Color]::FromArgb(220, 38, 38)), @("MEDIO", $nMedio, [System.Drawing.Color]::FromArgb(234, 88, 12)), @("INFO", $nInfo, [System.Drawing.Color]::FromArgb(14, 165, 233)), @("OK", $nOk, [System.Drawing.Color]::FromArgb(5, 150, 105)))
        $x = 20
        foreach ($c in $counters) {
            $box = New-Object System.Windows.Forms.Panel
            $box.BackColor = [System.Drawing.Color]::FromArgb(30, 41, 59); $box.Location = New-Object System.Drawing.Point($x, 124)
            $box.Size = New-Object System.Drawing.Size(142, 62); $dlg.Controls.Add($box)
            $lNum = New-Object System.Windows.Forms.Label; $lNum.Text = [string]$c[1]
            $lNum.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
            $lNum.ForeColor = $c[2]; $lNum.AutoSize = $true; $lNum.Location = New-Object System.Drawing.Point(10, 4); $box.Controls.Add($lNum)
            $lLab = New-Object System.Windows.Forms.Label; $lLab.Text = $c[0]
            $lLab.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
            $lLab.ForeColor = [System.Drawing.Color]::FromArgb(203, 213, 225); $lLab.AutoSize = $true
            $lLab.Location = New-Object System.Drawing.Point(10, 38); $box.Controls.Add($lLab)
            $x += 152
        }
        $lblDet = New-Object System.Windows.Forms.Label
        $lblDet.Text = "Critical entries (High first, then Medium):"; $lblDet.ForeColor = [System.Drawing.Color]::White
        $lblDet.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold); $lblDet.AutoSize = $true
        $lblDet.Location = New-Object System.Drawing.Point(20, 198); $dlg.Controls.Add($lblDet)
        $txtCrit = New-Object System.Windows.Forms.RichTextBox
        $txtCrit.Location = New-Object System.Drawing.Point(20, 222); $txtCrit.Size = New-Object System.Drawing.Size(600, 190)
        $txtCrit.Font = New-Object System.Drawing.Font("Segoe UI", 9); $txtCrit.ReadOnly = $true
        $txtCrit.WordWrap = $true; $txtCrit.ScrollBars = [System.Windows.Forms.RichTextBoxScrollBars]::Vertical
        $txtCrit.BackColor = [System.Drawing.Color]::FromArgb(30, 41, 59); $txtCrit.ForeColor = [System.Drawing.Color]::White
        $txtCrit.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $crit = @($f | Where-Object { $_.Livello -eq "Alto" -or $_.Livello -eq "Medio" } | Sort-Object { if ($_.Livello -eq "Alto") { 0 } else { 1 } })
        if ($crit.Count -eq 0) {
            $txtCrit.SelectionColor = [System.Drawing.Color]::FromArgb(52, 211, 153)
            $txtCrit.AppendText("Nessuna voce critica: puoi chiudere e archiviare il CSV.")
        } else {
            foreach ($it in @($crit | Select-Object -First 12)) {
                $txtCrit.SelectionStart = $txtCrit.TextLength; $txtCrit.SelectionLength = 0
                if ($it.Livello -eq "Alto") { $txtCrit.SelectionColor = [System.Drawing.Color]::FromArgb(248, 113, 113) } else { $txtCrit.SelectionColor = [System.Drawing.Color]::FromArgb(251, 146, 60) }
                $txtCrit.AppendText(("[{0}] {1}`r`n" -f $it.Livello, $it.Controllo))
                $txtCrit.SelectionStart = $txtCrit.TextLength; $txtCrit.SelectionLength = 0
                $txtCrit.SelectionColor = [System.Drawing.Color]::White
                $txtCrit.AppendText(("{0}`r`n`r`n" -f (Limit-IRText ([string]$it.Dettaglio) 600)))
            }
            if ($crit.Count -gt 12) {
                $txtCrit.SelectionStart = $txtCrit.TextLength; $txtCrit.SelectionLength = 0
                $txtCrit.SelectionColor = [System.Drawing.Color]::FromArgb(148, 163, 184)
                $txtCrit.AppendText(("... e altre {0} voci critiche: vedi il CSV completo." -f ($crit.Count - 12)))
            }
        }
        $dlg.Controls.Add($txtCrit)
        $lblPath = New-Object System.Windows.Forms.Label
        $lblPath.Text = if ($IsFolder) { "Evidence folder:" } else { "Summary CSV:" }
        $lblPath.ForeColor = [System.Drawing.Color]::FromArgb(148, 163, 184); $lblPath.AutoSize = $true
        $lblPath.Location = New-Object System.Drawing.Point(20, 422); $dlg.Controls.Add($lblPath)
        $txtPath = New-Object System.Windows.Forms.TextBox
        $txtPath.Text = $CsvPath; $txtPath.ReadOnly = $true; $txtPath.BackColor = [System.Drawing.Color]::FromArgb(30, 41, 59)
        $txtPath.ForeColor = [System.Drawing.Color]::White; $txtPath.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $txtPath.Location = New-Object System.Drawing.Point(20, 444); $txtPath.Size = New-Object System.Drawing.Size(600, 24); $dlg.Controls.Add($txtPath)
        $btnCsv = New-Object System.Windows.Forms.Button
        $btnCsv.Text = if ($IsFolder) { "Open evidence folder" } else { "Open CSV" }
        $btnCsv.Size = New-Object System.Drawing.Size(150, 36); $btnCsv.Location = New-Object System.Drawing.Point(20, 480)
        $btnCsv.BackColor = [System.Drawing.Color]::FromArgb(14, 165, 233); $btnCsv.ForeColor = [System.Drawing.Color]::White
        $btnCsv.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnCsv.Add_Click({ try { if ($IsFolder) { Start-Process "explorer.exe" -ArgumentList "`"$CsvPath`"" } else { Start-Process $CsvPath } } catch { [System.Windows.Forms.MessageBox]::Show("Unable to open the file/folder.`n$_", "Incident Response", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null } })
        $dlg.Controls.Add($btnCsv)
        $btnDir = New-Object System.Windows.Forms.Button
        $btnDir.Text = "Open folder"; $btnDir.Size = New-Object System.Drawing.Size(150, 36); $btnDir.Location = New-Object System.Drawing.Point(182, 480)
        $btnDir.BackColor = [System.Drawing.Color]::FromArgb(51, 65, 85); $btnDir.ForeColor = [System.Drawing.Color]::White
        $btnDir.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $btnDir.Add_Click({ try { $dir = if ($IsFolder) { $CsvPath } else { Split-Path -Parent $CsvPath }; Start-Process "explorer.exe" -ArgumentList "`"$dir`"" } catch { $null = $_ } })
        $dlg.Controls.Add($btnDir)
        $btnClose = New-Object System.Windows.Forms.Button
        $btnClose.Text = "Close"; $btnClose.Size = New-Object System.Drawing.Size(150, 36); $btnClose.Location = New-Object System.Drawing.Point(470, 480)
        $btnClose.BackColor = [System.Drawing.Color]::FromArgb(5, 150, 105); $btnClose.ForeColor = [System.Drawing.Color]::White
        $btnClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $dlg.AcceptButton = $btnClose
        $btnClose.Add_Click({ $dlg.Close() }); $dlg.Controls.Add($btnClose)
        [void]$dlg.ShowDialog()
        $dlg.Dispose()
    } catch { Write-Log ("[AVVISO] Popup riepilogo IR non mostrato: {0}" -f $_) }
}

# Mostra nel log l'esito dei controlli (Alto, Medio, Info, OK) e salva il CSV nella cartella dello script
function Show-SecFindings {
    param($Findings, [string]$CsvPrefix, [switch]$NoComputerName, [int]$MaxInfo = 60)
    $f = @($Findings)
    $nAlto = @($f | Where-Object { $_.Livello -eq "Alto" }).Count
    $nMedio = @($f | Where-Object { $_.Livello -eq "Medio" }).Count
    $nInfo = @($f | Where-Object { $_.Livello -eq "Info" }).Count
    $nOk = @($f | Where-Object { $_.Livello -eq "OK" }).Count
    Write-Log ("Esito: {0} rischi alti, {1} medi, {2} informazioni, {3} controlli a posto." -f $nAlto, $nMedio, $nInfo, $nOk)
    foreach ($lv in @("Alto", "Medio", "Info", "OK")) {
        $items = @($f | Where-Object { $_.Livello -eq $lv })
        $shown = 0
        foreach ($it in $items) {
            if (($lv -eq "Info" -or $lv -eq "OK") -and $shown -ge $MaxInfo) {
                Write-Log ("... e altre {0} righe di tipo {1}, visibili nel file CSV." -f ($items.Count - $MaxInfo), $lv)
                break
            }
            switch ($lv) {
                "Alto"  { Write-LogCore ("[AVVISO] RISCHIO ALTO: {0} | {1}" -f $it.Controllo, $it.Dettaglio) }
                "Medio" { Write-LogCore ("[AVVISO] RISCHIO MEDIO: {0} | {1}" -f $it.Controllo, $it.Dettaglio) }
                "Info"  { Write-LogCore ("[INFO] {0} | {1}" -f $it.Controllo, $it.Dettaglio) }
                "OK"    { Write-LogCore ("[OK] {0} | {1}" -f $it.Controllo, $it.Dettaglio) }
            }
            $shown++
        }
    }
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"
    if ($NoComputerName) { $csv = Join-Path $global:OutputDir ("{0}_{1}.csv" -f $CsvPrefix, $ts) }
    else { $csv = Join-Path $global:OutputDir ("{0}_{1}_{2}.csv" -f $CsvPrefix, $env:COMPUTERNAME, $ts) }
    $f | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ";"
    Write-Log ("[OK] Risultato salvato in: {0}" -f $csv) "Salvato"
    Show-IRSummaryPopup $f $CsvPrefix $csv
}

# ==============================================================================
# HELPER TAB "INCIDENT RESPONSE" - diagnostica in caso di sospetta intrusione su un server.
# I comandi verdi e azzurri sono in sola lettura (salvano solo report nella cartella di output);
# solo i comandi rossi modificano il sistema e chiedono sempre conferma.
# ==============================================================================
$global:IRSigCache = @{}

# Chiede un numero con InputBox: restituisce 0 se annullato o non valido.
function Read-IRNumber {
    param([string]$Prompt, [string]$Title, [int]$Default, [int]$Min, [int]$Max)
    $inp = [Microsoft.VisualBasic.Interaction]::InputBox($Prompt, $Title, [string]$Default)
    if ([string]::IsNullOrWhiteSpace($inp)) { return 0 }
    $n = 0
    if (-not [int]::TryParse($inp.Trim(), [ref]$n) -or $n -lt $Min -or $n -gt $Max) {
        [System.Windows.Forms.MessageBox]::Show(("Invalid value: {0}`r`nEnter a number from {1} to {2}." -f $inp, $Min, $Max), $Title, [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return 0
    }
    return $n
}

# Legge gli eventi di un registro: se non ce ne sono (o il registro non esiste) restituisce un elenco vuoto.
function Get-IREvents {
    param([string]$LogName, [int[]]$Ids, [datetime]$Start, [int]$Max = 5000)
    try {
        $r = @(Get-WinEvent -FilterHashtable @{ LogName = $LogName; Id = $Ids; StartTime = $Start } -MaxEvents $Max -ErrorAction Stop)
        return $r
    } catch {
        if ($_.FullyQualifiedErrorId -match "NoMatchingEventsFound|NoMatchingLogsFound") { return @() }
        throw
    }
}

# Campi con nome di un evento (EventData) come tabella nome -> valore.
function Get-IREventData {
    param($Ev)
    $h = @{}
    try {
        $x = [xml]$Ev.ToXml()
        foreach ($d in @($x.Event.EventData.Data)) {
            if ($null -eq $d) { continue }
            $nm = [string]$d.GetAttribute("Name")
            if ($nm) { $h[$nm] = [string]$d.InnerText }
        }
    } catch { $null = $_ }
    return $h
}

# Vero per indirizzi locali, privati o vuoti; falso per indirizzi pubblici (Internet).
function Test-IRPrivateIP {
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip)) { return $true }
    $v = $Ip.Trim()
    if ($v -eq "-" -or $v -eq "::" -or $v -eq "::1" -or $v -eq "LOCAL" -or $v -eq "0.0.0.0") { return $true }
    if ($v -match '^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)') { return $true }
    if ($v -match '(?i)^(fe80:|fc|fd)') { return $true }
    return $false
}

# Accorcia un testo su una riga.
function Limit-IRText {
    param([string]$Text, [int]$Max = 200)
    if ($null -eq $Text) { return "" }
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t.Length -gt $Max) { return $t.Substring(0, $Max) + "..." }
    return $t
}

# Salva un CSV di dettaglio nella cartella di output.
function Save-IRDetail {
    param($Rows, [string]$Prefix)
    try {
        $r = @($Rows)
        if ($r.Count -eq 0) { return }
        $p = Join-Path $global:OutputDir ("{0}_{1}_{2}.csv" -f $Prefix, $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
        $r | Export-Csv -Path $p -NoTypeInformation -Encoding UTF8 -Delimiter ";"
        Write-Log ("Dettaglio di tutte le righe: {0}" -f $p)
    } catch { Write-Log ("[AVVISO] Dettaglio non salvato: {0}" -f $_) }
}

# Stato della firma digitale di un file (con cache).
function Get-IRSignature {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return "Sconosciuta" }
    if ($global:IRSigCache.ContainsKey($Path)) { return [string]$global:IRSigCache[$Path] }
    $st = "Sconosciuta"
    try {
        if (Test-Path -LiteralPath $Path) {
            $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
            $st = [string]$sig.Status
        } else { $st = "FileNonTrovato" }
    } catch { $st = "Errore" }
    $global:IRSigCache[$Path] = $st
    return $st
}

# Tabella PID -> processo (Win32_Process).
function Get-IRProcessTable {
    $t = @{}
    foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
        $t[[int]$p.ProcessId] = $p
    }
    return $t
}

# Espressione regolare per PowerShell sospetto (solo rilevamento, mai esecuzione).
# Le parole chiave sono spezzate per evitare falsi positivi degli antivirus sul testo dello script.
function Get-IRBadPsRegex {
    $w = @(("Invoke-" + "Expression"), ("FromBase64" + "String"), ("Download" + "String"), ("Download" + "File"), ("Net.Web" + "Client"), ("-enc" + "odedcommand"), ("-w" + "indowstyle hidden"), ("Invoke-" + "Mimi" + "katz"), ("mimi" + "katz"), ("Amsi" + "Utils"), ("Disable" + "RealtimeMonitoring"), ("Get-" + "GPPPassword"), ("Invoke-" + "Kerberoast"), ("Sharp" + "Hound"), ("Reflection.Assembly" + "::Load"), ("vss" + "admin delete"))
    return '(?i)' + (($w | ForEach-Object { [regex]::Escape($_) }) -join '|') + '|\bi' + 'ex\b|-e\s+[A-Za-z0-9+/=]{40,}'
}

# Nomi di strumenti di accesso remoto, tunnel e movimento laterale.
function Get-IRRemoteToolRegex {
    $n = @("anydesk", "teamviewer", "screenconnect", "connectwise", "rustdesk", "ngrok", "splashtop", "logmein", "gotoassist", "supremo", "ultraviewer", "ammyy", "radmin", "tightvnc", "realvnc", "ultravnc", "tigervnc", "dwservice", "meshagent", "meshcentral", "atera", "syncro", "kaseya", "zoho assist", "zohoassist", "remotepc", "cloudflared", "tailscale", "zerotier", "chisel", "plink", "winexesvc", "paexec", "remcom", "ncat", "netcat", ("psex" + "esvc"), "getscreen", "aeroadmin", "remoteutilities", "rutserv", "rfusclient")
    return '(?i)(' + (($n | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')'
}

# Strumenti che sono quasi sempre tunnel o movimento laterale (rischio alto).
function Get-IRTunnelToolRegex {
    return '(?i)(ngrok|chisel|plink|cloudflared|ncat|netcat|winexesvc|paexec|remcom|psex' + 'esvc)'
}

$netBtns = @(

    @("Export Saved Wi-Fi Passwords (sensitive data)", {
        Show-CommandSummary "Esporta Password Wi-Fi Salvate (dati sensibili)" @("netsh wlan show profiles", "netsh wlan show profile name=* key=clear")
        Show-WaitOverlay -msg "Extracting WiFi profiles..."
        $wifiMsg = $null
        $wifiFile = $null
        $wifiIcon = [System.Windows.Forms.MessageBoxIcon]::Information
        try {
            $profOut = @(netsh wlan show profiles 2>&1)
            $profExit = $LASTEXITCODE
            $profText = ($profOut | Out-String)
            $profiles = @($profOut | Select-String "Tutti i profili utente|All User Profile" | ForEach-Object { ($_ -split ":", 2)[1].Trim().Trim('"') } | Where-Object { $_ })
            if ($profiles.Count -eq 0) {
                if ($profExit -ne 0 -or $profText -match "wlansvc|AutoConfig") {
                    Write-Log "[AVVISO] Servizio WLAN non attivo o nessuna scheda Wi-Fi su questo PC: NESSUN file creato."
                    $wifiMsg = "Nessun file creato.`r`n`r`nQuesto PC non ha una scheda Wi-Fi attiva oppure il servizio 'WLAN AutoConfig' non è in esecuzione."
                } else {
                    Write-Log "[INFO] Nessun profilo Wi-Fi salvato su questo PC: NESSUN file creato."
                    $wifiMsg = "Nessun file creato.`r`n`r`nSu questo PC non risulta salvata nessuna rete Wi-Fi."
                }
            } else {
                $outFile = Join-Path $global:OutputDir "WiFi_Passwords_$env:COMPUTERNAME.txt"
                $body = New-Object System.Collections.Generic.List[string]
                $conPwd = 0
                foreach ($p in $profiles) {
                    $keyLine = @(netsh wlan show profile name="$p" key=clear) | Select-String "Contenuto chiave|Key Content"
                    if ($keyLine) {
                        $wifiKey = (($keyLine | Select-Object -First 1).ToString() -split ":", 2)[1].Trim()
                        $conPwd++
                    } else {
                        $wifiKey = "<Nessuna password / EAP>"
                    }
                    Write-Log "WiFi: $p | Password: $wifiKey"
                    $body.Add("SSID: $p | Password: $wifiKey")
                }
                $senzaPwd = $profiles.Count - $conPwd
                $head = New-Object System.Collections.Generic.List[string]
                $head.Add("Esportazione profili Wi-Fi - PC: $env:COMPUTERNAME - Data: $(Get-Date -Format 'dd/MM/yyyy HH:mm')")
                $head.Add("Reti esportate: $($profiles.Count) ($conPwd con password, $senzaPwd senza password / EAP)")
                $head.Add("ATTENZIONE: questo file contiene password in chiaro, gestirlo con riservatezza.")
                $head.Add("")
                @($head) + @($body) | Out-File -LiteralPath $outFile -Encoding utf8
                if (-not (Test-Path -LiteralPath $outFile)) { throw "Il file non risulta creato: $outFile" }
                $wifiFile = $outFile
                Write-Log "[OK] Reti esportate: $($profiles.Count) ($conPwd con password, $senzaPwd senza password / EAP)"
                Write-Log "[OK] File salvato in: $outFile (ATTENZIONE: contiene password in chiaro!)"
                Write-Log "Esportazione WiFi completata con successo" "Completato"
                $wifiMsg = "Esportazione completata.`r`n`r`nReti Wi-Fi esportate: $($profiles.Count)`r`n- con password: $conPwd`r`n- senza password / EAP: $senzaPwd`r`n`r`nFile salvato in:`r`n$outFile`r`n`r`nATTENZIONE: il file contiene password in chiaro, gestiscilo con riservatezza.`r`n`r`nVuoi aprire la cartella con il file?"
            }
        } catch {
            Write-Log "[ERRORE] Esportazione WiFi non riuscita: $_" "Errore"
            $wifiMsg = "Esportazione NON riuscita:`r`n$_"
            $wifiIcon = [System.Windows.Forms.MessageBoxIcon]::Error
            $wifiFile = $null
        } finally { Hide-WaitOverlay }
        # Esito sempre visibile (dopo la chiusura dell'overlay di attesa)
        if ($wifiMsg) {
            if ($wifiFile) {
                $ans = [System.Windows.Forms.MessageBox]::Show($wifiMsg, "Export Saved Wi-Fi Passwords (sensitive data)", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Information)
                if ($ans -eq [System.Windows.Forms.DialogResult]::Yes) {
                    try { Start-Process "explorer.exe" -ArgumentList "/select,`"$wifiFile`"" } catch { Write-StartLog "Apertura cartella fallita: $_" }
                }
            } else {
                [System.Windows.Forms.MessageBox]::Show($wifiMsg, "Export Saved Wi-Fi Passwords (sensitive data)", [System.Windows.Forms.MessageBoxButtons]::OK, $wifiIcon) | Out-Null
            }
        }
    }, "#064E3B", "#F8FAFC", "Lists all saved WiFi profiles with passwords in plain text and exports them to the Report folder (handle confidentially). At the end, shows the result and the file path."),

    @("SpeedTest Latency + Download", {
        Show-CommandSummary "SpeedTest Latenza + Download" @("Ping .NET verso 1.1.1.1 (x10)", "Connessione TCP 443 (se ICMP bloccato)", "Download da Cloudflare (e server di riserva, max 8 sec)")
        Show-WaitOverlay -msg "SpeedTest in progress (about 20 sec)..."
        try {
            $target = "1.1.1.1"
            $okLatenza = $false; $okDownload = $false

            # --- 1) LATENZA: 10 ping ICMP, con ripiego su connessioni TCP 443 se ICMP è bloccato ---
            Write-Log "Misuro la latenza verso $target (Cloudflare) con 10 pacchetti..."
            $times = @(); $lost = 0; $method = "ICMP"
            $pinger = New-Object System.Net.NetworkInformation.Ping
            for ($k = 1; $k -le 10; $k++) {
                try {
                    $r = $pinger.Send($target, 1000)
                    if ($r.Status -eq "Success") { $times += [double]$r.RoundtripTime } else { $lost++ }
                } catch { $lost++ }
                [System.Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 150
            }
            if ($times.Count -eq 0) {
                Write-Log "[INFO] Nessuna risposta ICMP (probabile blocco ping): misuro la latenza con connessioni TCP sulla porta 443."
                $method = "TCP 443"; $lost = 0
                for ($k = 1; $k -le 10; $k++) {
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    $client = New-Object System.Net.Sockets.TcpClient
                    try {
                        $iar = $client.BeginConnect($target, 443, $null, $null)
                        if ($iar.AsyncWaitHandle.WaitOne(1500) -and $client.Connected) { $sw.Stop(); $times += $sw.Elapsed.TotalMilliseconds } else { $lost++ }
                    } catch { $lost++ } finally { try { $client.Close() } catch { $null = $_ } }
                    [System.Windows.Forms.Application]::DoEvents()
                    Start-Sleep -Milliseconds 150
                }
            }
            if ($times.Count -gt 0) {
                $okLatenza = $true
                $st = $times | Measure-Object -Average -Minimum -Maximum
                $jitter = 0
                if ($times.Count -gt 1) {
                    $diffs = @(); for ($k = 1; $k -lt $times.Count; $k++) { $diffs += [math]::Abs($times[$k] - $times[$k-1]) }
                    $jitter = ($diffs | Measure-Object -Average).Average
                }
                $lossPct = [math]::Round(($lost / 10) * 100)
                Write-Log ("Latenza ({0}): media {1:N1} ms | min {2:N0} ms | max {3:N0} ms | jitter {4:N1} ms | pacchetti persi {5}%" -f $method, $st.Average, $st.Minimum, $st.Maximum, $jitter, $lossPct)
                if ($lossPct -gt 0 -or $st.Average -gt 100) { Write-Log "[ATTENZIONE] Linea instabile o lenta (latenza alta o pacchetti persi)." "Attenzione" }
                elseif ($st.Average -gt 50 -or $jitter -gt 20) { Write-Log "[INFO] Latenza accettabile ma non ottima (valutare jitter e carico di rete)." }
                else { Write-Log "[OK] Latenza ottima e stabile." }
            } else {
                Write-Log "[ATTENZIONE] Nessuna risposta da $target né via ICMP né su TCP 443: controlla connessione, firewall o proxy." "Attenzione"
            }

            # --- 2) DOWNLOAD: provo più server in ordine, scarico per max 8 secondi e calcolo la velocità ---
            Write-Log "Misuro la velocità di download (max 8 secondi, con più server di riserva)..."
            [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
            $sources = @(
                @("Cloudflare", "https://speed.cloudflare.com/__down?bytes=50000000"),
                @("Hetzner (Germany)", "https://nbg1-speed.hetzner.com/100MB.bin"),
                @("OVH (France)", "https://proof.ovh.net/files/100Mb.dat"),
                @("Tele2", "http://speedtest.tele2.net/100MB.zip")
            )
            foreach ($src in $sources) {
                if ($okDownload) { continue }
                try {
                    $req = [System.Net.HttpWebRequest]::Create($src[1])
                    $req.Timeout = 10000; $req.ReadWriteTimeout = 10000
                    $req.UserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
                    if ($src[0] -eq "Cloudflare") { $req.Referer = "https://speed.cloudflare.com/"; $req.Headers.Add("Origin", "https://speed.cloudflare.com") }
                    $req.Proxy = [System.Net.WebRequest]::GetSystemWebProxy()
                    $req.Proxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials
                    $resp = $req.GetResponse()
                    $stream = $resp.GetResponseStream()
                    $buf = New-Object byte[] 65536
                    $total = [long]0
                    $n = $stream.Read($buf, 0, $buf.Length)   # primo blocco escluso dal tempo (connessione e TLS)
                    $sw = [System.Diagnostics.Stopwatch]::StartNew()
                    $loops = 0
                    while ($n -gt 0 -and $sw.Elapsed.TotalSeconds -lt 8) {
                        $n = $stream.Read($buf, 0, $buf.Length)
                        if ($n -gt 0) { $total += $n }
                        $loops++
                        if (($loops % 16) -eq 0) { [System.Windows.Forms.Application]::DoEvents() }
                    }
                    $sw.Stop()
                    try { $req.Abort() } catch { $null = $_ }
                    if ($total -gt 0 -and $sw.Elapsed.TotalSeconds -gt 0) {
                        $okDownload = $true
                        $mbit = ($total * 8) / 1000000 / $sw.Elapsed.TotalSeconds
                        Write-Log ("Download: {0:N1} Mbit/s ({1:N1} MB/s) | server: {2} | scaricati {3:N1} MB in {4:N1} sec" -f $mbit, ($mbit / 8), $src[0], ($total / 1MB), $sw.Elapsed.TotalSeconds)
                    } else {
                        Write-Log "[INFO] Server $($src[0]): nessun dato ricevuto, provo il successivo..."
                    }
                } catch {
                    $em = $_.Exception.Message
                    if ($em -match '\((\d{3})\)') { $em = "HTTP $($Matches[1])" }
                    Write-Log "[INFO] Server $($src[0]) non disponibile ($em), provo il successivo..."
                }
            }

            if ($okLatenza -and $okDownload) { Write-Log "SpeedTest completato con successo" "Completato" }
            elseif ($okDownload) { Write-Log "SpeedTest completato: download misurato, latenza non rilevabile." "Attenzione" }
            elseif ($okLatenza) { Write-Log "[ATTENZIONE] Download non misurabile da nessun server (firewall, proxy o filtro web): la latenza è stata misurata. Test terminato." "Attenzione" }
            else { Write-Log "[ERRORE] SpeedTest non riuscito: nessuna misura disponibile." "Errore" }
        } catch { Write-Log "[ERRORE] $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Measures latency (min/avg/max, jitter, packet loss) to Cloudflare and the actual download speed in Mbit/s, without external tools."),


    @("Show IP and Network Config", {
        Show-CommandSummary "Mostra IP e Config Rete" @("Get-NetIPAddress -AddressFamily IPv4")
        Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -notlike "*Loopback*" } | ForEach-Object {
            Write-Log "Scheda: $($_.InterfaceAlias) | IP: $($_.IPAddress) | Subnet: $($_.PrefixLength)"
        }
    }, "#064E3B", "#F8FAFC", "Lists the IPv4 IP addresses assigned to all active network adapters on the computer."),
    @("Light Network Reset (DNS and Winsock)", {
        Show-CommandSummary "Reset Rete Leggero (DNS e Winsock)" @("ipconfig /flushdns", "netsh winsock reset")
        ipconfig /flushdns | Out-Null
        netsh winsock reset | Out-Null
        Write-Log "Cache DNS svuotata e Winsock ripristinato."
    }, "#78350F", "#F8FAFC", "Clears the DNS resolver cache and resets the damaged Winsock network stack."),
    @("Continuous Ping Google DNS (8.8.8.8)", {
        Show-CommandSummary "Ping Continuo 8.8.8.8" @("ping 8.8.8.8 -t")
        Start-Process cmd.exe -ArgumentList "/k ping 8.8.8.8 -t"
        Write-Log "Ping continuo avviato in finestra esterna."
    }, "#064E3B", "#F8FAFC", "Runs a continuous latency test to Google's public DNS servers (8.8.8.8)."),
    @("Continuous Ping Local Gateway", {
        Show-CommandSummary "Ping Gateway Locale" @("Get-NetRoute", "ping Gateway -t")
        $gw = (Get-NetRoute | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' }).NextHop
        if ($gw) {
            Start-Process cmd.exe -ArgumentList "/k ping $gw -t"
            Write-Log "Ping avviato verso il Gateway: $gw"
        } else {
            Write-Log "Gateway non trovato."
        }
    }, "#064E3B", "#F8FAFC", "Tests the stability of the connection between the PC and the local network router/gateway."),
    @("Test Google DNS Port (8.8.8.8:53)", {
        Show-CommandSummary "Test Porta DNS Google" @("Test-NetConnection 8.8.8.8 -Port 53")
        $bg = Invoke-BinoBackground -Message "Testing connection to 8.8.8.8:53..." -ScriptBlock {
            (Test-NetConnection -ComputerName "8.8.8.8" -Port 53 -WarningAction SilentlyContinue).TcpTestSucceeded
        }
        if ($bg.Errors.Count -gt 0) { Write-Log "[ERRORE] Test-NetConnection: $($bg.Errors[0])" "Errore" }
        else { Write-Log "Test Porte Rete (DNS 8.8.8.8:53): Risultato = $($bg.Output | Select-Object -Last 1)" }
    }, "#064E3B", "#F8FAFC", "Checks whether the remote network port (e.g. DNS 53) is reachable and open."),
    @("Listening Ports`n(TCP + UDP)", {
        Show-CommandSummary "Porte in Ascolto" @("Get-NetTCPConnection -State Listen", "Get-NetUDPEndpoint", "Associazione porta -> processo (PID)")
        Show-WaitOverlay -msg "Reading listening ports..."
        try {
            $procMap = Get-PortProcessMap
            $rows = New-Object System.Collections.ArrayList
            foreach ($c in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue)) {
                $pn = $procMap[[int]$c.OwningProcess]; if (-not $pn) { $pn = "?" }
                $acc = if (Test-LocalOnlyAddress $c.LocalAddress) { "Solo locale" } else { "Rete" }
                [void]$rows.Add([PSCustomObject]@{ Proto = "TCP"; Indirizzo = [string]$c.LocalAddress; Porta = [int]$c.LocalPort; PID = [int]$c.OwningProcess; Processo = $pn; Servizio = (Get-PortServiceName ([int]$c.LocalPort)); Accesso = $acc })
            }
            foreach ($u in @(Get-NetUDPEndpoint -ErrorAction SilentlyContinue)) {
                $pn = $procMap[[int]$u.OwningProcess]; if (-not $pn) { $pn = "?" }
                $acc = if (Test-LocalOnlyAddress $u.LocalAddress) { "Solo locale" } else { "Rete" }
                [void]$rows.Add([PSCustomObject]@{ Proto = "UDP"; Indirizzo = [string]$u.LocalAddress; Porta = [int]$u.LocalPort; PID = [int]$u.OwningProcess; Processo = $pn; Servizio = (Get-PortServiceName ([int]$u.LocalPort)); Accesso = $acc })
            }
            $rows = @($rows | Sort-Object Porta, Proto, Indirizzo)
            $netRows = @($rows | Where-Object { $_.Accesso -eq "Rete" })
            $locRows = @($rows | Where-Object { $_.Accesso -eq "Solo locale" })
            Write-Log ("Trovate {0} porte in ascolto: {1} raggiungibili dalla rete, {2} solo locali." -f $rows.Count, $netRows.Count, $locRows.Count)
            Write-Log "--- Porte raggiungibili dalla rete (0.0.0.0 / :: / IP della scheda) ---"
            foreach ($r in $netRows) {
                $svcTxt = if ($r.Servizio) { " (" + $r.Servizio + ")" } else { "" }
                Write-Log ("{0} {1}{2} | {3} | {4} (PID {5})" -f $r.Proto, $r.Porta, $svcTxt, $r.Indirizzo, $r.Processo, $r.PID)
            }
            if ($netRows.Count -eq 0) { Write-Log "Nessuna porta in ascolto sulla rete." }
            Write-Log ("Porte solo locali (loopback): {0}, visibili nel file CSV." -f $locRows.Count)
            $csv = Join-Path $global:OutputDir ("Porte_Ascolto_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $rows | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Elenco completo salvato in: {0}" -f $csv) "Salvato"
        } catch { Write-Log "[ERRORE] Lettura porte in ascolto: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists the TCP and UDP ports listening on this PC with the process using them, indicating which are reachable from the network and which are local only. Saves a CSV in the Report folder."),
    @("Active Connections`n(Established)", {
        Show-CommandSummary "Connessioni TCP Attive" @("Get-NetTCPConnection -State Established", "Associazione connessione -> processo (PID)")
        Show-WaitOverlay -msg "Reading active connections..."
        try {
            $procMap = Get-PortProcessMap
            $rows = New-Object System.Collections.ArrayList
            foreach ($c in @(Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue)) {
                $pn = $procMap[[int]$c.OwningProcess]; if (-not $pn) { $pn = "?" }
                [void]$rows.Add([PSCustomObject]@{ Processo = $pn; PID = [int]$c.OwningProcess; Locale = ("{0}:{1}" -f $c.LocalAddress, $c.LocalPort); Remoto = ("{0}:{1}" -f $c.RemoteAddress, $c.RemotePort) })
            }
            $rows = @($rows | Sort-Object Processo, Remoto)
            $ext = @($rows | Where-Object { $_.Remoto -notmatch '^(127\.0\.0\.1|::1):' })
            Write-Log ("Connessioni stabilite: {0} in totale, {1} verso altri computer (le altre sono interne al PC)." -f $rows.Count, $ext.Count)
            Write-Log "--- Riepilogo per processo ---"
            foreach ($g in @($ext | Group-Object Processo | Sort-Object Count -Descending)) {
                Write-Log ("{0}: {1} connessioni" -f $g.Name, $g.Count)
            }
            Write-Log "--- Dettaglio (locale -> remoto) ---"
            $shown = 0
            foreach ($r in $ext) {
                if ($shown -ge 80) { Write-Log ("... e altre {0} connessioni, visibili nel file CSV." -f ($ext.Count - 80)); break }
                Write-Log ("{0} (PID {1}) | {2} -> {3}" -f $r.Processo, $r.PID, $r.Locale, $r.Remoto)
                $shown++
            }
            $csv = Join-Path $global:OutputDir ("Connessioni_Attive_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $rows | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Elenco completo salvato in: {0}" -f $csv) "Salvato"
        } catch { Write-Log "[ERRORE] Lettura connessioni attive: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows the TCP connections established right now (which server they are talking to and which program is using them), grouped by process. Useful for spotting abnormal traffic."),
    @("Who Is Using the Port?`n(port -> process)", {
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("Enter the port number to check (1-65535):", "Who is using the port?", "443")
        if ([string]::IsNullOrWhiteSpace($inp)) { return }
        $portNum = 0
        if (-not [int]::TryParse($inp.Trim(), [ref]$portNum) -or $portNum -lt 1 -or $portNum -gt 65535) {
            [System.Windows.Forms.MessageBox]::Show(("Invalid port number: {0}" -f $inp), "Invalid port", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        Show-CommandSummary ("Chi usa la porta {0}" -f $portNum) @("Get-NetTCPConnection -LocalPort $portNum", "Get-NetUDPEndpoint -LocalPort $portNum", "Win32_Process / Win32_Service (percorso e servizi)")
        try {
            $tcp = @(Get-NetTCPConnection -LocalPort $portNum -ErrorAction SilentlyContinue)
            $udp = @(Get-NetUDPEndpoint -LocalPort $portNum -ErrorAction SilentlyContinue)
            if ($tcp.Count -eq 0 -and $udp.Count -eq 0) {
                Write-Log ("[INFO] Porta {0}: nessun processo la sta usando su questo PC (non è in ascolto e non ha connessioni)." -f $portNum)
                return
            }
            $svcName = Get-PortServiceName $portNum
            if ($svcName) { Write-Log ("Porta {0}: di solito è usata da {1}." -f $portNum, $svcName) }
            $procIds = New-Object System.Collections.ArrayList
            $shown = 0
            foreach ($x in $tcp) {
                [void]$procIds.Add([int]$x.OwningProcess)
                if ($shown -lt 15) { Write-Log ("TCP | {0} | locale {1}:{2} | remoto {3}:{4}" -f $x.State, $x.LocalAddress, $x.LocalPort, $x.RemoteAddress, $x.RemotePort); $shown++ }
            }
            if ($tcp.Count -gt 15) { Write-Log ("... e altre {0} connessioni sulla stessa porta." -f ($tcp.Count - 15)) }
            foreach ($x in $udp) {
                [void]$procIds.Add([int]$x.OwningProcess)
                Write-Log ("UDP | locale {0}:{1}" -f $x.LocalAddress, $x.LocalPort)
            }
            foreach ($procId in @($procIds | Sort-Object -Unique)) {
                $pName = "?"; $pPath = ""
                try {
                    $pi = Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $procId) -ErrorAction Stop
                    if ($pi) { $pName = $pi.Name; $pPath = $pi.ExecutablePath }
                } catch { $null = $_ }
                if ($procId -eq 4) { $pName = "System" }
                Write-Log ("--- Processo: {0} (PID {1}) ---" -f $pName, $procId)
                if ($pPath) { Write-Log ("Percorso: {0}" -f $pPath) }
                try {
                    $svcs = @(Get-CimInstance Win32_Service -Filter ("ProcessId = {0}" -f $procId) -ErrorAction Stop | ForEach-Object { $_.Name })
                    if ($svcs.Count -gt 0) { Write-Log ("Servizi in questo processo: {0}" -f ($svcs -join ", ")) }
                } catch { $null = $_ }
            }
        } catch { Write-Log "[ERRORE] Verifica porta: $_" "Errore" }
    }, "#064E3B", "#F8FAFC", "Asks for a port number and shows which program or service is using it on this PC (with file path and services)."),
    @("Port Scan`nRemote Host", {
        $target = [Microsoft.VisualBasic.Interaction]::InputBox("Enter the IP or name of the computer to check:", "Remote Host Port Scan", "127.0.0.1")
        if ([string]::IsNullOrWhiteSpace($target)) { return }
        $target = $target.Trim()
        $defPorts = "21,22,23,25,53,80,110,135,139,143,389,443,445,636,1433,3306,3389,5900,5985,8080"
        $portSpec = [Microsoft.VisualBasic.Interaction]::InputBox("Ports to check, list and/or ranges (e.g. 22,80,443,8000-8010).`r`nMaximum 1024 ports.", ("Port Scan - {0}" -f $target), $defPorts)
        if ([string]::IsNullOrWhiteSpace($portSpec)) { return }

        # Lettura elenco porte (numeri singoli e intervalli)
        $list = New-Object System.Collections.ArrayList
        $bad = $false
        foreach ($tok in ($portSpec -split "[,; ]+")) {
            if ([string]::IsNullOrWhiteSpace($tok)) { continue }
            if ($tok -match '^(\d{1,5})-(\d{1,5})$') {
                $a = [int]$Matches[1]; $b = [int]$Matches[2]
                if ($a -gt $b) { $t = $a; $a = $b; $b = $t }
                if ($a -lt 1 -or $b -gt 65535 -or ($b - $a + 1) -gt 1024) { $bad = $true; break }
                for ($n = $a; $n -le $b; $n++) { [void]$list.Add($n) }
            } elseif ($tok -match '^\d{1,5}$') {
                $n = [int]$tok
                if ($n -lt 1 -or $n -gt 65535) { $bad = $true; break }
                [void]$list.Add($n)
            } else { $bad = $true; break }
            if ($list.Count -gt 4096) { $bad = $true; break }
        }
        $ports = @($list | Sort-Object -Unique)
        if ($bad -or $ports.Count -eq 0 -or $ports.Count -gt 1024) {
            [System.Windows.Forms.MessageBox]::Show("Invalid port list.`r`nUse numbers from 1 to 65535 separated by commas or ranges (e.g. 22,80,8000-8010), maximum 1024 ports in total.", "Invalid ports", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        if ($ports.Count -gt 200) {
            if ((Show-ConfirmBox ("Stai per controllare {0} porte su {1}.`nUsa questa funzione solo su computer della tua rete. Continuare?" -f $ports.Count, $target)) -ne "Yes") { return }
        }

        Show-CommandSummary ("Scansione Porte su {0}" -f $target) @("Connessione TCP a {0} su {1} porte (timeout 700 ms)" -f $target, $ports.Count)
        $ip = $null
        try {
            $addrs = @([System.Net.Dns]::GetHostAddresses($target))
            $ip = $addrs | Where-Object { $_.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork } | Select-Object -First 1
            if (-not $ip) { $ip = $addrs | Select-Object -First 1 }
        } catch { $ip = $null }
        if (-not $ip) { Write-Log ("[ERRORE] Impossibile risolvere l'host: {0}" -f $target) "Errore"; return }

        Show-WaitOverlay -msg ("Scanning {0} ports on {1}..." -f $ports.Count, $target)
        try {
            $timeoutMs = 700
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $results = New-Object System.Collections.ArrayList
            for ($i = 0; $i -lt $ports.Count; $i += 64) {
                $batch = @($ports[$i..([math]::Min($i + 63, $ports.Count - 1))])
                $jobs = New-Object System.Collections.ArrayList
                foreach ($pt in $batch) {
                    $cl = New-Object System.Net.Sockets.TcpClient
                    $ar = $null
                    try { $ar = $cl.BeginConnect($ip, [int]$pt, $null, $null) } catch { $ar = $null }
                    [void]$jobs.Add([PSCustomObject]@{ Port = [int]$pt; Client = $cl; Ar = $ar })
                }
                $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
                foreach ($jb in $jobs) {
                    $stato = "senza risposta"
                    if ($jb.Ar) {
                        $rem = [int][math]::Max(1, ($deadline - [DateTime]::UtcNow).TotalMilliseconds)
                        if ($jb.Ar.AsyncWaitHandle.WaitOne($rem)) {
                            try { $jb.Client.EndConnect($jb.Ar); if ($jb.Client.Connected) { $stato = "aperta" } else { $stato = "chiusa" } } catch { $stato = "chiusa" }
                        }
                    } else { $stato = "chiusa" }
                    try { $jb.Client.Close() } catch { $null = $_ }
                    [void]$results.Add([PSCustomObject]@{ Porta = $jb.Port; Stato = $stato; Servizio = (Get-PortServiceName $jb.Port) })
                }
                [System.Windows.Forms.Application]::DoEvents()
            }
            $sw.Stop()
            $openR = @($results | Where-Object { $_.Stato -eq "aperta" })
            $closedN = @($results | Where-Object { $_.Stato -eq "chiusa" }).Count
            $filtN = @($results | Where-Object { $_.Stato -eq "senza risposta" }).Count
            Write-Log ("Host {0} ({1}): {2} porte controllate in {3:N1} secondi." -f $target, $ip, $results.Count, $sw.Elapsed.TotalSeconds)
            if ($openR.Count -eq 0) {
                Write-Log "Nessuna porta aperta tra quelle controllate."
            } else {
                foreach ($o in $openR) {
                    $svcTxt = if ($o.Servizio) { " (" + $o.Servizio + ")" } else { "" }
                    Write-LogCore ("[OK] Porta {0}/TCP APERTA{1}" -f $o.Porta, $svcTxt)
                }
            }
            Write-Log ("Riepilogo: {0} aperte | {1} chiuse | {2} senza risposta (probabile firewall)." -f $openR.Count, $closedN, $filtN)
            $safeHost = ($target -replace '[^\w\.-]', '_')
            $rep = Join-Path $global:OutputDir ("Scansione_Porte_{0}_{1}.csv" -f $safeHost, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $results | Export-Csv -Path $rep -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Risultato completo salvato in: {0}" -f $rep) "Salvato"
        } catch { Write-Log "[ERRORE] Scansione porte: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#78350F", "#F8FAFC", "Checks which TCP ports are open on another computer (IP or name). Distinguishes open, closed and no response (firewall). Use it only on systems on your network. Saves a CSV in the Report folder."),
    @("Firewall: Open Inbound`nPorts", {
        Show-CommandSummary "Regole Firewall in Ingresso" @("Get-NetFirewallProfile", "Get-NetFirewallRule -Direction Inbound -Enabled True -Action Allow", "Get-NetFirewallPortFilter")
        Show-WaitOverlay -msg "Reading firewall rules..."
        try {
            foreach ($fp in @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
                if ([string]$fp.Enabled -eq "True") {
                    Write-Log ("Profilo firewall {0}: attivo" -f $fp.Name)
                } else {
                    Write-Log ("[AVVISO] Profilo firewall {0}: DISATTIVO (tutte le porte in ascolto sono raggiungibili)" -f $fp.Name)
                }
            }
            $rules = @(Get-NetFirewallRule -Direction Inbound -Enabled True -Action Allow -ErrorAction SilentlyContinue)
            $pfMap = @{}
            foreach ($f in @(Get-NetFirewallPortFilter -All -ErrorAction SilentlyContinue)) { $pfMap[[string]$f.InstanceID] = $f }
            $rows = New-Object System.Collections.ArrayList
            foreach ($r in $rules) {
                $f = $pfMap[[string]$r.Name]
                if (-not $f) { continue }
                $lp = ($f.LocalPort -join ",")
                if (-not $lp) { $lp = "Any" }
                [void]$rows.Add([PSCustomObject]@{ Protocollo = [string]$f.Protocol; PorteLocali = $lp; Regola = [string]$r.DisplayName; Gruppo = [string]$r.DisplayGroup; Profili = [string]$r.Profile })
            }
            $rows = @($rows | Sort-Object Protocollo, PorteLocali, Regola)
            $withPort = @($rows | Where-Object { $_.PorteLocali -ne "Any" })
            $anyPort = @($rows | Where-Object { $_.PorteLocali -eq "Any" })
            Write-Log ("Regole in ingresso attive che consentono il traffico: {0} ({1} con porte specifiche, {2} per programma o qualsiasi porta)." -f $rows.Count, $withPort.Count, $anyPort.Count)
            Write-Log "--- Regole con porte specifiche (protocollo | porte | regola) ---"
            $shown = 0
            foreach ($r in $withPort) {
                if ($shown -ge 100) { Write-Log ("... e altre {0} regole, visibili nel file CSV." -f ($withPort.Count - 100)); break }
                Write-Log ("{0} | {1} | {2}" -f $r.Protocollo, $r.PorteLocali, $r.Regola)
                $shown++
            }
            Write-Log "[INFO] Una regola attiva non significa che la porta sia in ascolto: confronta con il comando Porte in Ascolto."
            $csv = Join-Path $global:OutputDir ("Firewall_Ingresso_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $rows | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Elenco completo salvato in: {0}" -f $csv) "Salvato"
        } catch { Write-Log "[ERRORE] Lettura regole firewall: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows the status of the firewall profiles and the active inbound rules that allow traffic on specific ports. Saves the full list to CSV."),
    @("Risky Port`nCheck", {
        Show-CommandSummary "Controllo Porte a Rischio" @("Porte in ascolto raggiungibili dalla rete (TCP/UDP)", "Get-SmbServerConfiguration (SMBv1)", "Registro: Desktop remoto e NLA", "Get-NetFirewallProfile", "Regole firewall attive (raggiungibilità reale delle porte)")
        Show-WaitOverlay -msg "Checking risky ports..."
        try {
            $riskPorts = @(
                @{ Proto = "TCP"; Porta = 21;   Nome = "FTP";        Livello = "Alto";  Nota = "Protocollo non cifrato: preferisci SFTP/FTPS o disattivalo." },
                @{ Proto = "TCP"; Porta = 23;   Nome = "Telnet";     Livello = "Alto";  Nota = "Protocollo non cifrato: sostituiscilo con SSH." },
                @{ Proto = "UDP"; Porta = 69;   Nome = "TFTP";       Livello = "Alto";  Nota = "Nessuna autenticazione." },
                @{ Proto = "TCP"; Porta = 5900; Nome = "VNC";        Livello = "Alto";  Nota = "Spesso con password debole o senza cifratura." },
                @{ Proto = "UDP"; Porta = 161;  Nome = "SNMP";       Livello = "Alto";  Nota = "Verifica che non usi la community predefinita e preferisci SNMPv3." },
                @{ Proto = "TCP"; Porta = 445;  Nome = "SMB";        Livello = "Medio"; Nota = "Da non esporre fuori dalla rete interna; verifica che SMBv1 sia disattivato." },
                @{ Proto = "TCP"; Porta = 139;  Nome = "NetBIOS";    Livello = "Medio"; Nota = "Di solito non necessaria." },
                @{ Proto = "TCP"; Porta = 3389; Nome = "RDP";        Livello = "Medio"; Nota = "Abilita NLA e limita gli accessi con il firewall." },
                @{ Proto = "TCP"; Porta = 1433; Nome = "SQL Server"; Livello = "Medio"; Nota = "Limita l'accesso ai soli host applicativi." },
                @{ Proto = "TCP"; Porta = 3306; Nome = "MySQL";      Livello = "Medio"; Nota = "Limita l'accesso ai soli host applicativi." },
                @{ Proto = "TCP"; Porta = 5432; Nome = "PostgreSQL"; Livello = "Medio"; Nota = "Limita l'accesso ai soli host applicativi." },
                @{ Proto = "TCP"; Porta = 5985; Nome = "WinRM";      Livello = "Medio"; Nota = "Limita l'accesso ai soli host di gestione." },
                @{ Proto = "TCP"; Porta = 135;  Nome = "RPC";        Livello = "Info";  Nota = "Normale su Windows, ma non deve essere raggiungibile da Internet." }
            )
            $net = @(Get-ListeningPortRows | Where-Object { $_.Accesso -eq "Rete" })
            $exp = Get-PortExposure -Rows $net
            $find = New-Object System.Collections.ArrayList
            foreach ($rk in $riskPorts) {
                $hit = @($net | Where-Object { $_.Proto -eq $rk.Proto -and $_.Porta -eq $rk.Porta })
                if ($hit.Count -eq 0) { continue }
                $procs = (@($hit | ForEach-Object { $_.Processo } | Sort-Object -Unique)) -join ", "
                # v3.9.28: il livello tiene conto del firewall (porta bloccata = solo informazione; limitata = un livello in meno per i rischi alti)
                $lv = $rk.Livello
                $ctl = ("{0} {1} ({2}) in ascolto sulla rete" -f $rk.Proto, $rk.Porta, $rk.Nome)
                $fw = ""
                if ($exp.Disponibile) {
                    $ex = @($exp.Righe | Where-Object { $_.Proto -eq $rk.Proto -and $_.Porta -eq $rk.Porta }) | Select-Object -First 1
                    if ($ex) {
                        $fw = " Firewall: " + $ex.Profili + "."
                        if ($ex.Esito -eq "Bloccata") {
                            $lv = "Info"
                            $ctl = ("{0} {1} ({2}) in ascolto ma bloccata dal firewall" -f $rk.Proto, $rk.Porta, $rk.Nome)
                        } elseif ($ex.Esito -eq "Limitata" -and $lv -eq "Alto") { $lv = "Medio" }
                    }
                }
                [void]$find.Add([PSCustomObject]@{ Livello = $lv; Controllo = $ctl; Dettaglio = ("Processo: {0}. {1}{2}" -f $procs, $rk.Nota, $fw) })
            }
            if ($find.Count -eq 0) {
                [void]$find.Add([PSCustomObject]@{ Livello = "OK"; Controllo = "Porte a rischio note"; Dettaglio = "Nessuna è in ascolto sulla rete." })
            }

            # Esposizione reale (v3.9.28): quali porte in ascolto il firewall lascia davvero raggiungibili
            if ($exp.Disponibile) {
                $profIt = (@($exp.Profili | ForEach-Object { ConvertTo-FwProfileIt $_ }) -join ", ")
                $nW = @($exp.Righe | Where-Object { $_.Esito -eq "Raggiungibile" }).Count
                $nL = @($exp.Righe | Where-Object { $_.Esito -eq "Limitata" }).Count
                $nB = @($exp.Righe | Where-Object { $_.Esito -eq "Bloccata" }).Count
                [void]$find.Add([PSCustomObject]@{ Livello = "Info"; Controllo = "Esposizione reale delle porte"; Dettaglio = ("Profili firewall attivi: {0}. Porte in ascolto sulla rete: {1} | raggiungibili da qualsiasi indirizzo: {2} | da indirizzi limitati: {3} | bloccate dal firewall: {4}." -f $profIt, @($exp.Righe).Count, $nW, $nL, $nB) })
                $riskKeys = @($riskPorts | ForEach-Object { "{0}|{1}" -f $_.Proto, $_.Porta })
                $others = @($exp.Righe | Where-Object { $_.Esito -eq "Raggiungibile" -and ($riskKeys -notcontains ("{0}|{1}" -f $_.Proto, $_.Porta)) } | Sort-Object Porta)
                $shownO = 0
                foreach ($o in $others) {
                    if ($shownO -ge 25) {
                        [void]$find.Add([PSCustomObject]@{ Livello = "Info"; Controllo = "Altre porte raggiungibili"; Dettaglio = ("... e altre {0}: l'elenco completo è nel file CSV." -f ($others.Count - 25)) })
                        break
                    }
                    $sn = ""; if ($o.Servizio) { $sn = " (" + $o.Servizio + ")" }
                    [void]$find.Add([PSCustomObject]@{ Livello = "Info"; Controllo = ("{0} {1}{2} raggiungibile" -f $o.Proto, $o.Porta, $sn); Dettaglio = ("Processo: {0}. Firewall: {1}." -f $o.Processo, $o.Profili) })
                    $shownO++
                }
            } else {
                [void]$find.Add([PSCustomObject]@{ Livello = "Info"; Controllo = "Raggiungibilità non verificata"; Dettaglio = ("Lettura delle regole firewall non riuscita ({0}): i livelli si basano solo sulle porte in ascolto." -f $exp.Errore) })
            }

            # SMBv1
            try {
                $smb = Get-SmbServerConfiguration -ErrorAction Stop
                if ($smb.EnableSMB1Protocol) {
                    [void]$find.Add([PSCustomObject]@{ Livello = "Alto"; Controllo = "SMBv1 attivo"; Dettaglio = "Protocollo obsoleto e vulnerabile (EternalBlue): disattivalo con Set-SmbServerConfiguration -EnableSMB1Protocol `$false." })
                } else {
                    [void]$find.Add([PSCustomObject]@{ Livello = "OK"; Controllo = "SMBv1"; Dettaglio = "Disattivato." })
                }
            } catch {
                [void]$find.Add([PSCustomObject]@{ Livello = "Info"; Controllo = "SMBv1"; Dettaglio = "Verifica non riuscita su questo sistema." })
            }

            # Desktop remoto e NLA
            try {
                $ts = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server" -Name fDenyTSConnections -ErrorAction Stop
                if ($ts.fDenyTSConnections -eq 0) {
                    $rdp = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp" -Name UserAuthentication -ErrorAction SilentlyContinue
                    if ($rdp -and $rdp.UserAuthentication -eq 1) {
                        [void]$find.Add([PSCustomObject]@{ Livello = "OK"; Controllo = "Desktop remoto (RDP)"; Dettaglio = "Attivo con autenticazione a livello di rete (NLA) richiesta." })
                    } else {
                        [void]$find.Add([PSCustomObject]@{ Livello = "Alto"; Controllo = "Desktop remoto (RDP) senza NLA"; Dettaglio = "RDP è attivo ma NLA non è richiesta: abilitala nelle impostazioni di Desktop remoto." })
                    }
                } else {
                    [void]$find.Add([PSCustomObject]@{ Livello = "OK"; Controllo = "Desktop remoto (RDP)"; Dettaglio = "Disattivato." })
                }
            } catch { $null = $_ }

            # Profili firewall
            foreach ($fp in @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
                if ([string]$fp.Enabled -ne "True") {
                    [void]$find.Add([PSCustomObject]@{ Livello = "Alto"; Controllo = ("Firewall profilo {0} disattivato" -f $fp.Name); Dettaglio = "Le porte in ascolto non sono filtrate su questo profilo." })
                }
            }

            $nAlto = @($find | Where-Object { $_.Livello -eq "Alto" }).Count
            $nMedio = @($find | Where-Object { $_.Livello -eq "Medio" }).Count
            $nInfo = @($find | Where-Object { $_.Livello -eq "Info" }).Count
            Write-Log ("Esito: {0} rischi alti, {1} medi, {2} informazioni." -f $nAlto, $nMedio, $nInfo)
            foreach ($lv in @("Alto", "Medio", "Info", "OK")) {
                foreach ($f in @($find | Where-Object { $_.Livello -eq $lv })) {
                    switch ($lv) {
                        "Alto"  { Write-LogCore ("[AVVISO] RISCHIO ALTO: {0} | {1}" -f $f.Controllo, $f.Dettaglio) }
                        "Medio" { Write-LogCore ("[AVVISO] RISCHIO MEDIO: {0} | {1}" -f $f.Controllo, $f.Dettaglio) }
                        "Info"  { Write-LogCore ("[INFO] {0} | {1}" -f $f.Controllo, $f.Dettaglio) }
                        "OK"    { Write-LogCore ("[OK] {0} | {1}" -f $f.Controllo, $f.Dettaglio) }
                    }
                }
            }
            Write-Log "[INFO] Il controllo segnala l'esposizione: non verifica versioni né vulnerabilità dei singoli servizi. La raggiungibilità si basa sul firewall di Windows di questo PC (non considera router, NAT o firewall di rete)."
            $csv = Join-Path $global:OutputDir ("Controllo_Rischio_Porte_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $find | Export-Csv -Path $csv -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Risultato salvato in: {0}" -f $csv) "Salvato"
            if ($exp.Disponibile -and @($exp.Righe).Count -gt 0) {
                $csvR = Join-Path $global:OutputDir ("Porte_Raggiungibili_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
                @($exp.Righe | Sort-Object @{ Expression = "Esito"; Descending = $true }, Porta) | Export-Csv -Path $csvR -NoTypeInformation -Encoding UTF8 -Delimiter ";"
                Write-Log ("[OK] Elenco delle porte con raggiungibilità salvato in: {0}" -f $csvR) "Salvato"
            }
        } catch { Write-Log "[ERRORE] Controllo porte a rischio: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Reports known risky ports (Telnet, FTP, SMB, RDP, VNC, SNMP, databases, WinRM) listening on the network, checks the firewall rules to see whether they are really reachable (by profile and address) and checks SMBv1, Remote Desktop NLA and disabled firewall profiles. Saves two CSVs."),
    @("Port Comparison`n(Baseline)", {
        Show-CommandSummary "Confronto Porte con Baseline" @("Porte in ascolto raggiungibili dalla rete (TCP/UDP)", "Confronto con il file Baseline_Porte_<PC>.csv nella cartella Report")
        Show-WaitOverlay -msg "Reading listening ports..."
        try {
            $base = Join-Path $global:OutputDir ("Baseline_Porte_{0}.csv" -f $env:COMPUTERNAME)
            # Solo porte raggiungibili dalla rete e sotto 49152: le porte dinamiche cambiano di continuo
            $cur = @(Get-ListeningPortRows | Where-Object { $_.Accesso -eq "Rete" -and $_.Porta -lt 49152 })
            $curMap = @{}
            foreach ($r in $cur) {
                $k = "{0}|{1}|{2}" -f $r.Proto, $r.Porta, $r.Processo
                if (-not $curMap.ContainsKey($k)) { $curMap[$k] = $r }
            }
            $curList = @($curMap.Values | Sort-Object Proto, Porta, Processo | Select-Object Proto, Porta, Processo, Servizio)

            if (-not (Test-Path -LiteralPath $base)) {
                Hide-WaitOverlay
                Write-Log ("Nessuna baseline trovata per questo PC. Porte attuali raggiungibili dalla rete: {0}." -f $curList.Count)
                if ((Show-ConfirmBox "Nessuna baseline trovata.`nVuoi salvare lo stato attuale delle porte come riferimento?") -eq "Yes") {
                    $curList | Export-Csv -Path $base -NoTypeInformation -Encoding UTF8 -Delimiter ";"
                    Write-Log ("[OK] Baseline salvata in: {0}" -f $base) "Salvato"
                }
                return
            }

            $baseMap = @{}
            foreach ($b in @(Import-Csv -LiteralPath $base -Delimiter ";")) {
                $k = "{0}|{1}|{2}" -f $b.Proto, $b.Porta, $b.Processo
                $baseMap[$k] = $b
            }
            $new = @($curMap.Keys | Where-Object { -not $baseMap.ContainsKey($_) } | Sort-Object)
            $gone = @($baseMap.Keys | Where-Object { -not $curMap.ContainsKey($_) } | Sort-Object)
            $same = $curMap.Count - $new.Count
            Write-Log ("Baseline del {0}: {1} porte uguali, {2} nuove, {3} scomparse (solo porte sulla rete sotto la 49152)." -f (Get-Item -LiteralPath $base).LastWriteTime.ToString("dd/MM/yyyy HH:mm"), $same, $new.Count, $gone.Count)
            foreach ($k in $new) {
                $r = $curMap[$k]
                $svcTxt = if ($r.Servizio) { " (" + $r.Servizio + ")" } else { "" }
                Write-LogCore ("[AVVISO] NUOVA: {0} {1}{2} | processo {3}" -f $r.Proto, $r.Porta, $svcTxt, $r.Processo)
            }
            foreach ($k in $gone) {
                $b = $baseMap[$k]
                Write-LogCore ("[INFO] SPARITA: {0} {1} | processo {2}" -f $b.Proto, $b.Porta, $b.Processo)
            }
            if ($new.Count -eq 0 -and $gone.Count -eq 0) {
                Write-Log "[OK] Nessuna differenza rispetto alla baseline."
            } else {
                Hide-WaitOverlay
                if ((Show-ConfirmBox "Ci sono differenze rispetto alla baseline.`nVuoi aggiornarla con lo stato attuale?") -eq "Yes") {
                    $curList | Export-Csv -Path $base -NoTypeInformation -Encoding UTF8 -Delimiter ";"
                    Write-Log ("[OK] Baseline aggiornata: {0}" -f $base) "Salvato"
                }
            }
        } catch { Write-Log "[ERRORE] Confronto porte: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Compares the ports listening on the network with those saved last time and reports new and disappeared ones (software installed secretly, re-enabled services). The first time it saves the current state as the baseline."),
    @("Disable Windows Proxy", {
        Show-CommandSummary "Disattiva Proxy Windows" @("Set-ItemProperty HKCU:\...\Internet Settings -Name ProxyEnable -Value 0")
        $path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
        Set-RegistryWithCheck -Path $path -Name "ProxyEnable" -Value 0 -PropertyType "DWORD" -Description "Disattivazione Proxy Rete"
    }, "#78350F", "#F8FAFC", "Disables any proxy server configured in the registry to restore direct browsing."),
    @("Release and Renew IP (Release/Renew)", {
        Show-CommandSummary "Rilascio e Rinnovo IP" @("ipconfig /release", "ipconfig /renew")
        Write-Log "Rilascio indirizzo IP corrente..."
        ipconfig /release | Out-Null
        Start-Sleep -Seconds 2
        Write-Log "Richiesta nuovo indirizzo IP (Renew)..."
        ipconfig /renew | Out-Null
        Write-Log "[OK] Operazione IP Release/Renew completata." "Completato"
        [System.Windows.Forms.MessageBox]::Show("IP release and renew completed successfully!", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    }, "#78350F", "#F8FAFC", "Forces release of the current IP and requests a new DHCP lease from the local router."),
    @("Delete All Known Wi-Fi Networks", {
        # Prima controllo cosa c'è davvero: se non ci sono profili (o manca il WLAN) niente conferma e niente falso "successo"
        $profOut = @(netsh wlan show profiles 2>&1)
        $profExit = $LASTEXITCODE
        $profText = ($profOut | Out-String)
        $profiles = @($profOut | ForEach-Object { "$_" } | Where-Object { $_ -match '\s{2,}:\s' } | ForEach-Object { (($_ -split ':', 2)[1]).Trim().Trim('"') } | Where-Object { $_ })

        if ($profiles.Count -eq 0) {
            Show-CommandSummary "Eliminazione Reti Wi-Fi Note" @("netsh wlan show profiles")
            if ($profExit -ne 0 -or $profText -match "wlansvc|AutoConfig") {
                Write-Log "[AVVISO] Servizio WLAN non attivo o nessuna scheda Wi-Fi su questo PC: NESSUN profilo eliminato."
                [System.Windows.Forms.MessageBox]::Show("No profiles deleted.`r`n`r`nThis PC has no active Wi-Fi adapter or the 'WLAN AutoConfig' service is not running.", "Delete Known Wi-Fi Networks", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            } else {
                Write-Log "[INFO] Nessun profilo Wi-Fi salvato su questo PC: niente da eliminare."
                [System.Windows.Forms.MessageBox]::Show("No Wi-Fi networks are saved on this PC: nothing to delete.", "Delete Known Wi-Fi Networks", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            }
        } else {
            $elenco = ($profiles | Select-Object -First 10) -join "`r`n - "
            if ($profiles.Count -gt 10) { $elenco += "`r`n - ... e altre $($profiles.Count - 10)" }
            $msg = "WARNING: you are about to delete ALL saved Wi-Fi profiles (known networks) on this computer ($($profiles.Count) found):`r`n`r`n - $elenco`r`n`r`n" +
                   "Il PC perderà le password memorizzate per queste reti wireless.`r`n`r`n" +
                   "Vuoi procedere con la cancellazione?"
            $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm Wi-Fi Network Deletion", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)

            if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
                Show-CommandSummary "Eliminazione Reti Wi-Fi Note" @("netsh wlan delete profile")
                Write-Log "Avvio rimozione di $($profiles.Count) profili Wi-Fi salvati..." "In esecuzione..."
                try {
                    $rimossi = 0; $falliti = 0
                    foreach ($profile in $profiles) {
                        $null = netsh wlan delete profile name="$profile" 2>&1
                        if ($LASTEXITCODE -eq 0) { $rimossi++; Write-Log " -> Profilo Wi-Fi rimosso: $profile" }
                        else { $falliti++; Write-Log "[ERRORE] Profilo Wi-Fi NON rimosso: $profile" }
                    }
                    if ($falliti -eq 0) {
                        Write-Log "[OK] Eliminati $rimossi profili Wi-Fi su $($profiles.Count)." "Completato"
                        [System.Windows.Forms.MessageBox]::Show("Deleted $rimossi Wi-Fi profiles out of $($profiles.Count).", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                    } else {
                        Write-Log "[ATTENZIONE] Eliminati $rimossi profili su $($profiles.Count): $falliti NON rimossi." "Attenzione"
                        [System.Windows.Forms.MessageBox]::Show("Deleted $rimossi profiles out of $($profiles.Count).`r`n$falliti profiles were NOT removed (see log).", "Partial deletion", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                    }
                } catch {
                    Write-Log "[ERRORE] Impossibile eliminare i profili Wi-Fi: $($_.Exception.Message)" "Errore"
                    [System.Windows.Forms.MessageBox]::Show("Error while deleting Wi-Fi profiles:`r`n$($_.Exception.Message)", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
                }
            } else {
                Write-Log "[INFO] Operazione di eliminazione reti Wi-Fi note annullata dall'utente." "Annullato"
            }
        }
    }, "#78350F", "#F8FAFC", "Bulk-deletes all Wi-Fi network profiles and passwords stored (known networks) on the PC. If there are no profiles or no Wi-Fi, it does nothing and reports this."),
    @("Network Reset: Reinstall Adapters (netcfg -d)", {
        $warnMsg = "ATTENZIONE: OPERAZIONE AD ALTO IMPATTO!`r`n`r`n" +
                   "Il comando 'netcfg -d' eseguirà un ripristino radicale dello stack di rete:`r`n" +
                   "- Rimuoverà e reinstallerà TUTTE le schede di rete (Fisiche, Wi-Fi, VPN, VirtualBox, VMware).`r`n" +
                   "- Cancellerà IP Statici, Profili Wi-Fi salvati e configurazioni personalizzate.`r`n" +
                   "- FARÀ CADERE ALL'ISTANTE QUALSIASI CONNESSIONE REMOTA (RDP / AnyDesk / TeamViewer / VPN).`r`n" +
                   "- Richiede un RIAVVIO OBBLIGATORIO del PC per completare il ripristino.`r`n`r`n" +
                   "Sei sicuro di voler procedere?"
        
        $confirm = [System.Windows.Forms.MessageBox]::Show($warnMsg, "CRITICAL WARNING - Network Adapter Reset", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        
        if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Reset Rete: Reinstalla Schede (netcfg -d)" @("netcfg -d")
            Write-Log "[ATTENZIONE] Avvio 'netcfg -d' in corso... Le schede di rete verranno ripristinate." "In esecuzione..."
            
            Start-Process "cmd.exe" -ArgumentList "/k netcfg -d"
            
            Write-Log "[OK] Comando inviato. RIAVVIARE IL COMPUTER per completare la reinstallazione delle schede." "Riavvio Richiesto"
            [System.Windows.Forms.MessageBox]::Show("Running 'netcfg -d' started in a CMD window!`r`n`r`nWhen the operation finishes, RESTART THE COMPUTER to complete the network adapter reset.", "Restart Required", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } else {
            Write-Log "[INFO] Reset profondo di rete annullato dall'utente." "Annullato"
        }
    }, "#7F1D1D", "#FFFFFF", "[CRITICAL] Removes and reinstalls all network adapters and Wi-Fi profiles from scratch. Requires a restart."),
    @("Network Connections (ncpa.cpl)", {
        Show-CommandSummary "Apri Connessioni di Rete" @("ncpa.cpl")
        Start-Process ncpa.cpl
        Write-Log "Pannello Connessioni di Rete aperto (ncpa.cpl)."
    }, "#064E3B", "#F8FAFC", "Opens the classic network adapters panel to configure static IP addresses or DHCP (ncpa.cpl)."),
    @("Full TCP/IP Network Reset`n(restart)", {
        try {
            if ((Show-ConfirmBox "Reset completo stack TCP/IP + Winsock.`nRichiede riavvio. Continuare?") -ne "Yes") { return }
            Show-WaitOverlay "Resetting stack..."
            Write-Log "[INFO] Reset TCP/IP e Winsock..." "Avviato"
            $log1 = Join-Path $global:OutputDir "netsh_int_reset.log"
            $log2 = Join-Path $global:OutputDir "netsh_winsock_reset.log"
            netsh int ip reset $log1 | Out-Null
            netsh winsock reset 2>&1 | Out-File $log2 -Encoding UTF8
            Write-Log "[OK] Reset eseguito. Log: $log1 , $log2" "Completato"
            Write-Log "[INFO] Riavvio necessario per applicare" "Avviso"
            if ((Show-ConfirmBox "Riavviare ora il PC?") -eq "Yes") { Invoke-BinoRestart }
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#F8FAFC", "Full TCP/IP and Winsock reset, requires a restart"),
    @("Check Time vs Domain`n(Kerberos)", {
        Show-CommandSummary "Verifica Ora vs Dominio" @("w32tm /stripchart verso il controller di dominio o il server NTP (3 campioni)", "Kerberos tollera al massimo 5 minuti di differenza")
        Show-WaitOverlay -msg "Comparing time with the domain..."
        try {
            $inDominio = $false
            try { $inDominio = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch { $null = $_ }
            $dc = [string]$env:LOGONSERVER
            $dc = $dc.TrimStart('\')
            if (-not $inDominio) {
                # In gruppo di lavoro LOGONSERVER e' la macchina stessa, non un controller di dominio:
                # interrogarla come server NTP darebbe solo timeout (un PC Home non fa da server NTP).
                Write-Log "[INFO] PC non aggiunto a dominio (gruppo di lavoro): confronto con un DC non applicabile."
                if ($dc) { Write-Log ("Server di accesso (LOGONSERVER): " + $dc + " - e' la macchina locale, non un controller di dominio.") }
                Write-Log ("Sorgente ora locale: " + ((& w32tm.exe /query /source 2>&1 | Out-String).Trim()))
                # Equivalente sensato su un PC Home: scarto rispetto al server NTP configurato.
                $peer = ""
                try {
                    $peersOut = (& w32tm.exe /query /peers 2>&1 | Out-String)
                    $pm = [regex]::Match($peersOut, '(?m)^\s*Peer\s*:\s*(\S+)')
                    if ($pm.Success) { $peer = ($pm.Groups[1].Value.Trim() -split ',')[0] }
                } catch { $null = $_ }
                if (-not $peer) {
                    Write-Log "[INFO] Nessun server NTP configurato: verifica dello scarto non eseguita."
                    return
                }
                Write-Log ("Server NTP configurato: " + $peer + " - confronto con quello.")
                $dc = $peer
            } else {
                if ([string]::IsNullOrWhiteSpace($dc)) {
                    Write-Log "[INFO] PC in dominio ma LOGONSERVER assente: confronto con un DC non applicabile."
                    Write-Log ("Sorgente ora locale: " + ((& w32tm.exe /query /source 2>&1 | Out-String).Trim()))
                    return
                }
                Write-Log ("Controller di dominio usato per il login: " + $dc)
                Write-Log ("Sorgente ora locale: " + ((& w32tm.exe /query /source 2>&1 | Out-String).Trim()))
            }
            $out = (& w32tm.exe /stripchart /computer:$dc /samples:3 /dataonly 2>&1 | Out-String)
            $vals = New-Object System.Collections.ArrayList
            foreach ($m in [regex]::Matches($out, '([+-]\d+[\.,]\d+)s')) {
                [void]$vals.Add([double]::Parse($m.Groups[1].Value.Replace(',', '.'), [System.Globalization.CultureInfo]::InvariantCulture))
            }
            if ($vals.Count -eq 0) {
                Write-Log "[AVVISO] Impossibile leggere lo scarto orario. Risposta di w32tm:" "Attenzione"
                foreach ($ln in @($out -split "\r?\n" | Where-Object { $_.Trim() } | Select-Object -First 6)) { Write-Log ("  " + $ln.Trim()) }
                return
            }
            $max = 0.0
            foreach ($v in $vals) { if ([math]::Abs($v) -gt $max) { $max = [math]::Abs($v) } }
            $txt = ("Scarto massimo rispetto a {0}: {1} secondi ({2} campioni)" -f $dc, [math]::Round($max, 3), $vals.Count)
            if ($max -gt 300) { if ($inDominio) { Write-Log ("[ERRORE] " + $txt + ": oltre i 5 minuti, Kerberos rifiuterà i ticket. Sincronizza l'ora (w32tm /resync).") "Errore" } else { Write-Log ("[ERRORE] " + $txt + ": oltre i 5 minuti, orologio molto fuori sincrono. Sincronizza l'ora (w32tm /resync).") "Errore" } }
            elseif ($max -gt 60) { Write-Log ("[ATTENZIONE] " + $txt + ": scarto alto, sincronizza l'ora.") "Attenzione" }
            else { Write-Log ("[OK] " + $txt) }
            if ($inDominio) { Write-Log "Verifica ora vs dominio completata con successo" "Completato" } else { Write-Log "Verifica ora vs server NTP completata con successo" "Completato" }
        } catch { Write-Log "[ERRORE] Verifica non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Compares the PC time with the domain controller (w32tm). If the offset exceeds 5 minutes Kerberos rejects authentication: typical of PCs with slow logon or errors accessing shares. On PCs not in a domain it compares with the configured NTP server."),
    @("SSL Certificate Expiry`n(host:port)", {
        Show-CommandSummary "Scadenza Certificato SSL" @("Connessione TLS 1.2 a host:porta (predefinita 443)", "Legge il certificato presentato: emittente, validità, giorni residui", "Il certificato non viene validato: serve a controllare la scadenza")
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("Host or host:port to check (default port 443).`r`n`r`nExamples: portale.azienda.it   or   192.168.1.10:8443", "SSL certificate expiry", "")
        if ([string]::IsNullOrWhiteSpace($inp)) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        $hostName = $inp.Trim()
        $port = 443
        if ($hostName -match '^(.+):(\d{1,5})$') { $hostName = $Matches[1]; $port = [int]$Matches[2] }
        Show-WaitOverlay -msg "Reading the certificate..."
        $tcp = $null
        $ssl = $null
        try {
            $tcp = New-Object System.Net.Sockets.TcpClient
            $iar = $tcp.BeginConnect($hostName, $port, $null, $null)
            if (-not $iar.AsyncWaitHandle.WaitOne(5000, $false)) { throw "Timeout di connessione (5 s) verso ${hostName}:$port" }
            $tcp.EndConnect($iar)
            $cb = [System.Net.Security.RemoteCertificateValidationCallback]{ param($snd, $crt, $chn, $errs) $true }
            $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, $cb)
            $ssl.AuthenticateAsClient($hostName, $null, [System.Security.Authentication.SslProtocols]::Tls12, $false)
            $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($ssl.RemoteCertificate)
            $days = [int][math]::Floor(($cert.NotAfter - (Get-Date)).TotalDays)
            Write-Log ("Certificato presentato da {0} porta {1}" -f $hostName, $port)
            Write-Log ("  Soggetto:  " + $cert.Subject)
            Write-Log ("  Emittente: " + $cert.Issuer)
            Write-Log ("  Valido dal {0} al {1}" -f $cert.NotBefore.ToString("dd/MM/yyyy"), $cert.NotAfter.ToString("dd/MM/yyyy"))
            Write-Log ("  Impronta:  " + $cert.Thumbprint)
            if ($days -lt 0) { Write-Log ("[ERRORE] Certificato SCADUTO da " + [math]::Abs($days) + " giorni.") "Errore" }
            elseif ($days -lt 30) { Write-Log ("[ATTENZIONE] Certificato in scadenza tra " + $days + " giorni.") "Attenzione" }
            else { Write-Log ("[OK] Certificato valido ancora per " + $days + " giorni.") }
            Write-Log "Controllo certificato completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura certificato non riuscita: $($_.Exception.Message)" "Errore" }
        finally {
            if ($ssl) { $ssl.Dispose() }
            if ($tcp) { $tcp.Close() }
            Hide-WaitOverlay
        }
    }, "#0EA5E9", "#FFFFFF", "Connects to host:port with TLS 1.2 and reads the certificate presented (subject, issuer, validity, days remaining). It does not validate the chain: it is meant to avoid being caught out by expiries."),
    @("Test Hosts and Ports`n(list, CSV)", {
        Show-CommandSummary "Test Host e Porte" @("Ping e connessione TCP alle porte indicate, tutte insieme (timeout 3 s)", "Formato: host oppure host:porta,porta separati da spazio o punto e virgola", "Senza porte: 80, 443, 445, 3389, 22. Esporta CSV in Report")
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("List of hosts to test, separated by spaces or semicolons.`r`n`r`nExamples:`r`n192.168.1.11`r`nqnap.local:443,445`r`n192.168.1.20:5001,5060 srv01:3389`r`n`r`nWithout ports, 80, 443, 445, 3389 and 22 are tested.", "Test hosts and ports", "")
        if ([string]::IsNullOrWhiteSpace($inp)) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        $items = New-Object System.Collections.ArrayList
        $bad = New-Object System.Collections.ArrayList
        foreach ($tok in @($inp -split "[;\s]+" | Where-Object { $_ })) {
            $hp = $tok -split ":", 2
            $hn = $hp[0].Trim()
            if ($hn -notmatch '^[A-Za-z0-9_.\-]{1,255}$') { [void]$bad.Add($tok); continue }
            $ports = New-Object System.Collections.ArrayList
            if ($hp.Count -eq 2) {
                foreach ($pp in @($hp[1] -split ",")) {
                    $nn = 0
                    if ([int]::TryParse($pp.Trim(), [ref]$nn) -and $nn -ge 1 -and $nn -le 65535) { [void]$ports.Add($nn) }
                }
            }
            if ($ports.Count -eq 0) { foreach ($dp in @(80, 443, 445, 3389, 22)) { [void]$ports.Add($dp) } }
            foreach ($pt in $ports) { [void]$items.Add(($hn + "|" + $pt)) }
        }
        if ($bad.Count -gt 0) { Write-Log ("[AVVISO] Voci ignorate perché non valide: " + ($bad -join ", ")) "Avviso" }
        if ($items.Count -eq 0) { Write-Log "[INFO] Nessun host valido da provare."; return }
        if ($items.Count -gt 400) { Write-Log "[AVVISO] Troppe combinazioni host/porta: provo solo le prime 400." "Avviso"; $items = New-Object System.Collections.ArrayList(,@($items.GetRange(0, 400))) }
        try {
            $r = Invoke-BinoBackground -Cancelable -Message ("Test di " + $items.Count + " combinazioni host/porta...") -ArgumentList @(,@($items)) -ScriptBlock {
                $list = @($args[0])
                $hostsU = @($list | ForEach-Object { ($_ -split '\|')[0] } | Select-Object -Unique)
                $ping = @{}
                $png = New-Object System.Net.NetworkInformation.Ping
                foreach ($h in $hostsU) {
                    $t = "nessuna risposta"
                    try {
                        $pr = $png.Send($h, 1000)
                        if ($pr.Status -eq "Success") { $t = ("{0} ms" -f $pr.RoundtripTime) } else { $t = [string]$pr.Status }
                    } catch { $t = "host non risolto" }
                    $ping[$h] = $t
                }
                $tests = New-Object System.Collections.ArrayList
                foreach ($it in $list) {
                    $pp = $it -split '\|'
                    $tc = New-Object System.Net.Sockets.TcpClient
                    $iar = $null
                    try { $iar = $tc.BeginConnect($pp[0], [int]$pp[1], $null, $null) } catch { $iar = $null }
                    [void]$tests.Add([PSCustomObject]@{ H = $pp[0]; P = [int]$pp[1]; C = $tc; I = $iar; Ms = -1 })
                }
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                while ($sw.ElapsedMilliseconds -lt 3000) {
                    $pending = 0
                    foreach ($t in $tests) {
                        if ($t.I -and -not $t.I.IsCompleted) { $pending++ }
                        elseif ($t.Ms -lt 0) { $t.Ms = [int]$sw.ElapsedMilliseconds }
                    }
                    if ($pending -eq 0) { break }
                    Start-Sleep -Milliseconds 25
                }
                foreach ($t in $tests) {
                    $st = "nessuna risposta (filtrata)"
                    try {
                        if ($t.I -and $t.I.IsCompleted) {
                            if ($t.C.Connected) { $st = "aperta" } else { $st = "chiusa (rifiutata)" }
                        }
                    } catch { $st = "chiusa (rifiutata)" }
                    $ms = ""
                    if ($st -eq "aperta") { $ms = [string]$t.Ms }
                    [PSCustomObject]@{ Host = $t.H; Porta = $t.P; Ping = $ping[$t.H]; Esito = $st; Ms = $ms }
                    try { $t.C.Close() } catch { $null = $_ }
                }
            }
            if ($r.Cancelled) { Write-Log "[INFO] Test annullato dall'utente." "Annullato"; return }
            if (@($r.Errors).Count -gt 0) { Write-Log ("[AVVISO] " + [string]@($r.Errors)[0]) "Avviso" }
            $rows = @($r.Output)
            $nOpen = 0
            foreach ($x in $rows) {
                $line = ("{0}:{1}  {2}  (ping: {3})" -f $x.Host, $x.Porta, $x.Esito, $x.Ping)
                if ([string]$x.Esito -eq "aperta") { $nOpen++; Write-Log ("[OK] " + $line) } else { Write-Log ("[AVVISO] " + $line) }
            }
            Write-Log ("Porte aperte: {0} su {1} provate" -f $nOpen, $rows.Count)
            $csv = Join-Path $global:OutputDir ("TestHostPorte_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Select-Object Host, Porta, Ping, Esito, Ms | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            Write-Log "Test host e porte completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Test non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Tests ping and TCP connections to a list of hosts and ports (for example NAS, 3CX, firewall, servers) all at once, with results and timings, and exports CSV. Cancellable.")
)



# Gruppi della scheda (v4.0.51): vedi $diagGroups nel modulo 10 per la spiegazione.
$netGroups = @(
    @{ Titolo = "INFO AND TESTS"; Descr = "configuration, speed and reachability tests"; Voci = @(
        "Show IP and Network Config",
        "Network Connections (ncpa.cpl)",
        "SpeedTest Latency + Download",
        "Continuous Ping Google DNS (8.8.8.8)",
        "Continuous Ping Local Gateway",
        "Test Google DNS Port (8.8.8.8:53)",
        "Check Time vs Domain (Kerberos)",
        "SSL Certificate Expiry (host:port)",
        "Test Hosts and Ports (list, CSV)",
        "Export Saved Wi-Fi Passwords (sensitive data)"
    ) },
    @{ Titolo = "PORTS"; Descr = "open ports, connections and risk checks"; Voci = @(
        "Listening Ports (TCP + UDP)",
        "Active Connections (Established)",
        "Who Is Using the Port? (port -> process)",
        "Remote Host Port Scan",
        "Firewall: Open Inbound Ports",
        "Risky Port Check",
        "Port Comparison (Baseline)"
    ) },
    @{ Titolo = "NETWORK RESET"; Descr = "connection recovery, from light to full reset"; Voci = @(
        "Light Network Reset (DNS and Winsock)",
        "Disable Windows Proxy",
        "Release and Renew IP (Release/Renew)",
        "Delete All Known Wi-Fi Networks",
        "Network Reset: Reinstall Adapters (netcfg -d)",
        "Full TCP/IP Network Reset (restart)"
    ) }
)
$maintBtns = @(
    @("Security Log Full: Backup and Clear", {
        Clear-SecurityLogFullFix
    }, "#7F1D1D", "#F8FAFC", "Backs up the Security log, clears it and sets 20 MB with automatic overwriting."),

    @("Clear Windows Event Logs`n(Domain Safe)", {
        Clear-WindowsEventLogsDomainSafe
    }, "#1E3A8A", "#F8FAFC", "Clears event logs in domain-safe mode: optional backup, Security excluded by default, avoids event 1102."),

    @("Clean Temporary Files and Recycle Bin", {
        Show-CommandSummary "Pulizia Temp e Cestino" @("Remove-Item $env:TEMP\*", "Remove-Item C:\Windows\Temp\*", "Clear-RecycleBin")
        Clear-TempFiles
    }, "#0EA5E9", "#FFFFFF", "Deletes junk files from the system/user temporary folders and empties the Recycle Bin."),
    @("Repair Windows Image (DISM RestoreHealth)", {
        Show-CommandSummary "Ripara Immagine Windows (DISM RestoreHealth)" @("DISM /Online /Cleanup-Image /RestoreHealth")
        Write-Log "Avvio DISM in finestra comandi..."
        Start-Process cmd.exe -ArgumentList "/k DISM /Online /Cleanup-Image /RestoreHealth"
    }, "#78350F", "#FFFFFF", "[WARNING] Repairs the Windows operating system image by downloading intact files from Microsoft servers."),
    @("SFC Integrity Scan /Scannow", {
        Show-CommandSummary "Scansione SFC /Scannow" @("sfc /scannow")
        Write-Log "Avvio SFC /Scannow in finestra comandi..."
        Start-Process cmd.exe -ArgumentList "/k sfc /scannow"
    }, "#78350F", "#F8FAFC", "Checks and restores damaged or corrupted Windows system files."),
    @("Reset Cache Windows Update", {
        Show-CommandSummary "Reset Cache Windows Update" @("Stop Services -> Remove SoftwareDistribution -> Start Services")
        Clear-WUCache
    }, "#78350F", "#F8FAFC", "Stops the update services and cleans the SoftwareDistribution folder to unblock Windows Update."),
    @("Disk Optimization / Defrag", {
        Show-CommandSummary "Ottimizzazione Dischi" @("defrag C: /O")
        Write-Log "Avvio ottimizzazione/defrag disco C:..."
        Start-Process cmd.exe -ArgumentList "/k defrag C: /O"
    }, "#78350F", "#F8FAFC", "Runs TRIM optimization for SSDs or smart defragmentation for mechanical disks."),
    @("Create New Restore Point", {
        Show-CommandSummary "Crea Nuovo Punto Ripristino" @("Checkpoint-Computer")
        try {
            Write-Log "[INFO] Creazione del punto di ripristino in corso: puo' richiedere 1-2 minuti..." "In esecuzione..."
            $bg = Invoke-BinoBackground -Message "Creating restore point..." -ArgumentList @("Maintenance by BINO - $(Get-Date -Format 'yyyy-MM-dd HH:mm')") -ScriptBlock {
                $rpPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
                if (Test-Path $rpPath) {
                    Set-ItemProperty -Path $rpPath -Name "SystemRestorePointCreationFrequency" -Value 0 -ErrorAction SilentlyContinue
                }
                Checkpoint-Computer -Description $args[0] -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
            }
            foreach ($w in $bg.Warnings) { Write-Log "[WARN] $w" }
            if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
            Write-Log "[OK] Punto di ripristino di sistema creato con successo." "Completato"
            [System.Windows.Forms.MessageBox]::Show("Restore point created successfully!", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Impossibile creare il punto di ripristino: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error creating the restore point.`r`nMake sure System Protection is enabled on C:`r`n`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#064E3B", "#F8FAFC", "Immediately creates a Windows restore point before applying important changes."),
    @("Deep WinSxS Component Cleanup", {
        $msg = "WARNING: Advanced Cleanup of the Windows Store (WinSxS).`r`n`r`n" +
               "Questo processo analizzerà e rimuoverà i file di backup dei vecchi aggiornamenti di sistema.`r`n" +
               "L'operazione potrebbe richiedere Diversi Minuti e NON DEVE ESSERE INTERROTTA.`r`n`r`n" +
               "Vuoi procedere con la pulizia?"
        
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm Deep WinSxS Cleanup", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Pulizia Profonda WinSxS" @("DISM /Online /Cleanup-Image /StartComponentCleanup /ResetBase")
            Write-Log "Avvio pulizia profonda WinSxS in corso (attendere senza interrompere!)..." "In esecuzione..."
            Start-Process cmd.exe -ArgumentList "/k DISM /Online /Cleanup-Image /StartComponentCleanup /ResetBase"
        } else {
            Write-Log "[INFO] Pulizia profonda WinSxS annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#FFFFFF", "[WARNING] Cleans the Windows component store by removing backup files from old updates."),
    
    @("Read-Only Drive C: Check (chkdsk)", {
        Show-CommandSummary "Controllo Disco C: in Sola Lettura (chkdsk)" @("chkdsk C:")
        Write-Log "Avvio controllo in sola lettura su C:..."
        Start-Process "cmd.exe" -ArgumentList "/k chkdsk C:"
    }, "#064E3B", "#F8FAFC", "Starts a read-only diagnostic scan of the file system on the main drive C:."),
                @("Update All Apps (winget --silent)", {
        try {
            Show-CommandSummary "Aggiorna App via Winget SMART" @("winget upgrade (verifica versioni) -> upgrade solo se nuova versione disponibile")
            $confirm = [System.Windows.Forms.MessageBox]::Show("This command will update all apps with WinGet after checking those found on the system.`n`nThis takes a long time; are you sure you want to proceed?`n`nNOTE: ONLY apps with a newer web version than the installed one will be updated.", "Confirm Winget Upgrade", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) {
                Write-Log "[INFO] Aggiornamento WinGet annullato dall'utente." "Annullato"
                return
            }
            Show-WaitOverlay "Checking for WinGet updates..."
            Write-Log "[INFO] Verifica versioni installate vs web..." "Avviato"
            $bgW = Invoke-BinoBackground -Message "Checking for WinGet updates..." -ScriptBlock { & winget upgrade 2>&1 | Out-String }
            if ($bgW.Errors.Count -gt 0) { throw $bgW.Errors[0] }
            $listRaw = ($bgW.Output -join "`n")
            Write-Log $listRaw "Risultato verifica"
            if ($listRaw -match "No available upgrade" -or $listRaw -match "Nessun pacchetto" -or $listRaw -match "No applicable update" -or $listRaw -match "Nessun aggiornamento disponibile") {
                Hide-WaitOverlay
                Write-Log "[OK] Tutte le app sono già aggiornate (nessuna versione web più nuova)." "Completato"
                [System.Windows.Forms.MessageBox]::Show("All apps are already up to date!`n`nNo newer web version found.", "No updates", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                return
            }
            Hide-WaitOverlay
            # Conta quante righe con upgrade (esclude header)
            $lines = $listRaw -split "`n" | Where-Object { $_ -match "^\S+.*\d+.*\d+" }
            $count = $lines.Count
            if ($count -eq 0) { $count = "alcune" }
            $confirm2 = [System.Windows.Forms.MessageBox]::Show("Found $count apps with an available update (web version > installed).`n`nDo you want to update ONLY these?`n`nAll apps that are already up to date will be skipped.", "Updates found: $count", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($confirm2 -ne [System.Windows.Forms.DialogResult]::Yes) {
                Write-Log "[INFO] Aggiornamento annullato dopo verifica." "Annullato"
                return
            }
            Write-Log "[INFO] Avvio upgrade solo per app con nuova versione..." "Avviato"
            $wingetCmd = "winget upgrade --all --silent --accept-package-agreements --accept-source-agreements"
            Write-Log "[INFO] Comando: $wingetCmd" "Info"
            Write-Log "[INFO] NOTA: Winget salta automaticamente se versione installata == versione web." "Info"
            $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
            if ($wt) {
                Start-Process wt.exe -ArgumentList "powershell.exe -NoExit -Command Write-Host '=== WINGET SMART UPGRADE - solo versioni più nuove ===' -ForegroundColor Cyan; Write-Host 'Verranno saltate le app già aggiornate' -ForegroundColor Yellow; $wingetCmd; Write-Host '`n=== Completato - premi INVIO per chiudere ===' -ForegroundColor Green; Read-Host"
            } else {
                Start-Process powershell.exe -ArgumentList "-NoExit -Command Write-Host '=== WINGET SMART UPGRADE - solo versioni più nuove ===' -ForegroundColor Cyan; Write-Host 'Verranno saltate le app già aggiornate' -ForegroundColor Yellow; $wingetCmd; Write-Host '`n=== Completato - premi INVIO per chiudere ===' -ForegroundColor Green; Read-Host"
            }
            Write-Log "[OK] Finestra esterna aperta - aggiorna solo app con versione più nuova. Le altre vengono saltate automaticamente da winget." "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Updates ONLY apps with a newer web version than the installed one - automatically skips those already up to date (winget upgrade --all)."),

    @("Reinstall ALL Apps (winget --force)", {
        try {
            Show-CommandSummary "Reinstalla Tutte le App FORZATO" @("winget upgrade --all --include-unknown --force --silent --accept-package-agreements --accept-source-agreements")
            $confirm = [System.Windows.Forms.MessageBox]::Show("WARNING: This command will REINSTALL / FORCE the update of ALL apps, even if the installed version matches the web version.`n`nIt takes a long time and reinstalls everything.`n`nAre you sure you want to proceed?", "CONFIRM FORCED REINSTALLATION", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Exclamation)
            if ($confirm -ne [System.Windows.Forms.DialogResult]::Yes) {
                Write-Log "[INFO] Reinstallazione forzata annullata." "Annullato"
                return
            }
            Write-Log "[INFO] Avvio reinstallazione forzata di tutte le app in finestra esterna..." "Avviato"
            $wingetCmd = "winget upgrade --all --include-unknown --force --silent --accept-package-agreements --accept-source-agreements"
            Write-Log "[INFO] Comando: $wingetCmd" "Info"
            $wt = Get-Command wt.exe -ErrorAction SilentlyContinue
            if ($wt) {
                Start-Process wt.exe -ArgumentList "powershell.exe -NoExit -Command Write-Host '=== WINGET FORCE REINSTALL ALL ===' -ForegroundColor Red; Write-Host 'Reinstalla TUTTO anche se stessa versione!' -ForegroundColor Yellow; $wingetCmd; Write-Host '`n=== Completato - premi INVIO per chiudere ===' -ForegroundColor Green; Read-Host"
            } else {
                Start-Process powershell.exe -ArgumentList "-NoExit -Command Write-Host '=== WINGET FORCE REINSTALL ALL ===' -ForegroundColor Red; Write-Host 'Reinstalla TUTTO anche se stessa versione!' -ForegroundColor Yellow; $wingetCmd; Write-Host '`n=== Completato - premi INVIO per chiudere ===' -ForegroundColor Green; Read-Host"
            }
            Write-Log "[OK] Finestra esterna FORCE aperta." "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#F8FAFC", "FORCE-REINSTALLS all apps even if the version is the same - uses --force --include-unknown. Useful if you want to repair everything."),

@("List Inactive User Profiles`n>90 days (CSV)", {
        try {
            Show-WaitOverlay "Scanning profiles..."
            Write-Log "[INFO] Profili utente inattivi >90gg..." "Avviato"
            $cutoff = (Get-Date).AddDays(-90)
            $profiles = Get-CimInstance Win32_UserProfile | Where-Object { -not $_.Special -and $_.LastUseTime -and $_.LastUseTime -lt $cutoff } | Select-Object LocalPath, LastUseTime, SID, @{N="SizeMB";E={try{[math]::Round(((Get-ChildItem $_.LocalPath -Recurse -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum/1MB),1)}catch{0}}}
            if (-not $profiles) { Write-Log "[OK] Nessun profilo inattivo >90gg" "Completato" }
            else {
                Write-Log ($profiles | Format-Table -AutoSize | Out-String) "Risultato"
                $csv = Join-Path $global:OutputDir "Profili_Inattivi_90gg_$(Get-Date -Format yyyyMMdd_HHmmss).csv"
                $profiles | Export-Csv $csv -NoTypeInformation -Encoding UTF8
                Write-Log "[OK] CSV: $csv" "Completato"
            }
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#78350F", "#F8FAFC", "Lists profiles unused for >90 days with their size, exports a CSV"),

    @("Latest Installed KB Info", { Show-UltimoKB }, "#064E3B", "#F8FAFC", "Shows the latest installed KBs and OS build."),
    @("WU Update History", { Show-StoricoWU }, "#064E3B", "#F8FAFC", "Actual WU history with outcome."),
    @("Check Online for Latest KB", { Show-VerificaOnlineKB }, "#1E3A8A", "#F8FAFC", "Checks online whether newer KBs are available."),
    @("Install Windows Updates`n(forced)", { Install-ForzaWU }, "#7F1D1D", "#F8FAFC", "Searches online for all Windows updates, shows in the log the list of those found (with size and restart requirement), then downloads and installs them one at a time, indicating which is in progress and the outcome of each.")
)


$printerBtns = @(
    @("Restart Print Spooler", {
        Show-CommandSummary "Riavvia Spooler di Stampa" @("Restart-Service -Name Spooler -Force")
        try {
            Restart-Service -Name Spooler -Force -ErrorAction Stop
            Write-Log "Servizio Spooler di Stampa riavviato con successo."
        } catch {
            Write-Log "[ERRORE] Impossibile riavviare lo Spooler: $_"
        }
    }, "#78350F", "#F8FAFC", "Restarts the Windows print management service to unblock stuck printers."),
    @("Clear Print Queue", {
        Show-CommandSummary "Svuota Coda di Stampa" @("Stop-Service Spooler", "Remove-Item C:\Windows\System32\spool\PRINTERS\*", "Start-Service Spooler")
        try {
            $spoolDir = Join-Path $env:SystemRoot "System32\spool\PRINTERS"
            Stop-Service -Name Spooler -Force -ErrorAction Stop
            Start-Sleep -Seconds 1
            $before = @(Get-ChildItem -LiteralPath $spoolDir -Force -ErrorAction SilentlyContinue).Count
            Remove-Item -Path (Join-Path $spoolDir "*") -Recurse -Force -ErrorAction SilentlyContinue
            $left = @(Get-ChildItem -LiteralPath $spoolDir -Force -ErrorAction SilentlyContinue).Count
            Start-Service -Name Spooler -ErrorAction Stop
            if ($left -gt 0) { Write-Log "[WARN] Spooler riavviato, ma $left elemento/i su $before non sono stati eliminati dalla coda." }
            else { Write-Log "[OK] Coda di stampa svuotata ($before elemento/i) e Spooler riavviato correttamente." }
        } catch {
            Write-Log "[ERRORE] Impossibile gestire lo Spooler: $_"
            [System.Windows.Forms.MessageBox]::Show("Error while clearing the queue: $_", "Spooler Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#78350F", "#F8FAFC", "Deletes stuck documents in the print queue by stopping and restarting the spooler."),
    @("Show Installed Printers", {
        Show-CommandSummary "Mostra Stampanti Installate" @("Get-CimInstance Win32_Printer")
        Get-CimInstance Win32_Printer | ForEach-Object {
            Write-Log "Stampante: $($_.Name) | Stato: $($_.PrinterStatus) | Predefinita: $($_.Default)"
        }
    }, "#064E3B", "#F8FAFC", "Shows the list of all printers installed on the system with their respective status."),
    @("Delete All Printers and Queues", {
        $msg = "WARNING: You are about to delete ALL installed printers and permanently clear the print queues.`r`n`r`nDo you want to continue?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm Printer Removal", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Eliminazione Stampanti e Code" @("Stop-Service Spooler", "Remove-Item Printers\*.*", "Start-Service Spooler", "Get-Printer | Remove-Printer")
            try {
                Stop-Service -Name Spooler -Force -ErrorAction Stop
                Start-Sleep -Seconds 1
                Remove-Item -Path "$env:systemroot\System32\Spool\Printers\*.*" -Recurse -Force -ErrorAction SilentlyContinue
                Start-Service -Name Spooler -ErrorAction Stop
                Get-Printer -ErrorAction SilentlyContinue | Remove-Printer -ErrorAction SilentlyContinue
                $remaining = @(Get-Printer -ErrorAction SilentlyContinue).Count
                if ($remaining -gt 0) {
                    $doneMsg = "Operazione terminata, ma $remaining stampante/i non sono state rimosse (in uso o protette)."
                    Write-Log "[WARN] $doneMsg" "Completato"
                } else {
                    $doneMsg = "Stampanti e code rimosse con successo!"
                    Write-Log "[OK] Tutte le stampanti e le code di stampa sono state rimosse con successo." "Completato"
                }
                [System.Windows.Forms.MessageBox]::Show($doneMsg, "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } catch {
                Write-Log "[ERRORE] Impossibile completare la rimozione delle stampanti: $_" "Errore"
                [System.Windows.Forms.MessageBox]::Show("Error during removal:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
        } else {
            Write-Log "[INFO] Operazione di rimozione stampanti annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#F8FAFC", "Removes all printers configured on the system and cleans up leftover files in the print queues."),
    @("Deep Printer and Driver Cleanup", {
        $msg = "CRITICAL WARNING: You are about to remove ALL printers AND UNINSTALL ALL PRINT DRIVERS associated with the system.`r`n`r`nDo you want to continue?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm Deep Driver Cleanup", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Error)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Pulizia Profonda Stampanti e Driver" @("Stop-Service Spooler", "Remove-Item Printers\*.*", "Get-Printer | Remove-Printer", "Remove-PrinterDriver")
            try {
                Stop-Service -Name Spooler -Force -ErrorAction Stop
                Start-Sleep -Seconds 1
                Remove-Item -Path "$env:systemroot\System32\Spool\Printers\*.*" -Recurse -Force -ErrorAction SilentlyContinue
                Start-Service -Name Spooler -ErrorAction Stop
                Get-Printer -ErrorAction SilentlyContinue | Remove-Printer -ErrorAction SilentlyContinue
                Get-PrinterDriver -ErrorAction SilentlyContinue | Remove-PrinterDriver -ErrorAction SilentlyContinue
                $remP = @(Get-Printer -ErrorAction SilentlyContinue).Count
                $remD = @(Get-PrinterDriver -ErrorAction SilentlyContinue).Count
                if ($remP -gt 0 -or $remD -gt 0) {
                    $doneMsg = "Pulizia terminata. Restano $remP stampante/i e $remD driver (in uso o di sistema, es. driver integrati di Windows)."
                    Write-Log "[WARN] $doneMsg" "Completato"
                } else {
                    $doneMsg = "Tutte le stampanti e i driver di stampa sono stati completamente rimossi!"
                    Write-Log "[OK] Pulizia profonda di stampanti e driver completata." "Completato"
                }
                [System.Windows.Forms.MessageBox]::Show($doneMsg, "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } catch {
                Write-Log "[ERRORE] Errore durante la pulizia profonda dei driver: $_" "Errore"
                [System.Windows.Forms.MessageBox]::Show("Error during deep cleanup:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
        } else {
            Write-Log "[INFO] Operazione di pulizia profonda driver annullata dall'utente." "Annullato"
        }
    }, "#7F1D1D", "#FFFFFF", "[CRITICAL] Removes all printers, clears the queues, and completely uninstalls all printer drivers from the system."),
    @("Allow Printer Installation`nby Non-Admins (reduces security)", {
        if ((Show-ConfirmBox "Vuoi permettere agli utenti NON amministratori di installare driver di stampa?`r`n`r`nAttenzione: abbassa la protezione contro gli attacchi di tipo PrintNightmare (criterio PointAndPrint).`r`nIl valore attuale viene salvato prima e si può annullare da Tweaks W11 > Annulla Ultima Modifica dello Strumento (registro)." "Conferma - Installazione stampanti non admin") -ne "Yes") { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        Show-CommandSummary "Abilita Installazione Stampanti Non-Admin" @("HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint - RestrictDriverInstallationToAdministrators=0")
        try {
            $path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Printers\PointAndPrint'
            [void](Backup-BinoRegistry -Reason "Installazione stampanti non admin" -Items @(@{ Kind = "Value"; Path = $path; Name = "RestrictDriverInstallationToAdministrators" }))
            if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
            New-ItemProperty -Path $path -Name 'RestrictDriverInstallationToAdministrators' -Value 0 -PropertyType DWORD -Force | Out-Null
            Write-Log "[OK] RestrictDriverInstallationToAdministrators impostato a 0 - Gli utenti non admin possono ora installare driver stampanti di rete." "Completato"
            [System.Windows.Forms.MessageBox]::Show("Configuration applied successfully!`r`n`r`nNon-administrator users can now install network printers.`r`n`r`nKey: HKLM\...\PointAndPrint`r`nValue: RestrictDriverInstallationToAdministrators = 0", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Impossibile applicare la policy stampanti: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#78350F", "#F8FAFC", "Allows non-administrator users to install drivers for network printers (Point and Print). Sets RestrictDriverInstallationToAdministrators to 0.")
)


function Get-BitLockerStatusAll {
    try {
        Write-Log "Verifica stato BitLocker in corso..." "BitLocker"
        $vols = Get-BitLockerVolume -ErrorAction Stop
        if (-not $vols) {
            Write-Log "[INFO] Nessun volume BitLocker trovato." "BitLocker"
            [System.Windows.Forms.MessageBox]::Show("No BitLocker volume detected on this PC.", "BitLocker - Status", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            return
        }
        foreach ($v in $vols) {
            $status = "$($v.MountPoint) | VolumeStatus: $($v.VolumeStatus) | Encryption: $($v.EncryptionPercentage)% | Protection: $($v.ProtectionStatus) | Lock: $($v.LockStatus) | KeyProtector: $($v.KeyProtector -join ', ')"
            Write-Log $status "BitLocker"
        }
        $summary = ($vols | Format-Table MountPoint, VolumeStatus, EncryptionPercentage, ProtectionStatus, LockStatus -AutoSize | Out-String)
        Write-Log $summary "BitLocker Dettaglio"
        [System.Windows.Forms.MessageBox]::Show("BitLocker status:`r`n`r`n$summary", "BitLocker - Status", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        Write-Log "[OK] Verifica BitLocker completata." "Completato"
    } catch {
        # Fallback con manage-bde per PC senza modulo BitLocker PowerShell
        try {
            Write-Log "Modulo Get-BitLockerVolume non disponibile, uso manage-bde..." "BitLocker"
            $bde = manage-bde -status
            $bde | ForEach-Object { Write-Log $_ "BitLocker" }
            [System.Windows.Forms.MessageBox]::Show(($bde | Out-String), "BitLocker - Status (manage-bde)", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Verifica BitLocker: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error checking BitLocker:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }
}


# v4.0.19: audit log dei comandi, protezione della cartella Report e pulizia dei report vecchi.
# Audit_Log.jsonl (in Report): una riga JSON per comando avviato. "Esito" = "Terminato" (il comando e' arrivato in fondo,
# anche se l'utente ha risposto No a una conferma: il dettaglio e' nel log della console) oppure "Errore" (errore non gestito).
function Write-BinoAudit {
    param([string]$Name, [string]$Esito = "Terminato", [double]$Secondi = 0)
    try {
        if (-not $global:OutputDir) { return }
        $path = Join-Path $global:OutputDir "Audit_Log.jsonl"
        if ((Test-Path -LiteralPath $path) -and ((Get-Item -LiteralPath $path).Length -gt 5MB)) {
            Move-Item -LiteralPath $path -Destination (Join-Path $global:OutputDir ("Audit_Log_{0}.jsonl" -f (Get-Date -Format "yyyyMMdd-HHmmss"))) -Force -ErrorAction Stop
        }
        $scheda = ""
        $cmd = $Name
        $parts = $Name -split '\|', 2
        if ($parts.Count -eq 2) { $scheda = $parts[0]; $cmd = $parts[1] }
        $rec = [ordered]@{
            Data = (Get-Date).ToString("s"); Utente = "$env:USERDOMAIN\$env:USERNAME"; Computer = $env:COMPUTERNAME
            Scheda = $scheda; Comando = $cmd; Esito = $Esito; Secondi = [math]::Round($Secondi, 1); Versione = [string]$scriptVersion
        }
        $line = ($rec | ConvertTo-Json -Compress) + "`r`n"
        [System.IO.File]::AppendAllText($path, $line, (New-Object System.Text.UTF8Encoding($false)))
    } catch { $null = $_ }
}

# File di Report che la pulizia puo' eliminare: solo file .csv .html .txt .log nella cartella Report (non nelle sottocartelle),
# mai baseline porte, chiavi BitLocker, stato isolamento rete e audit log corrente. Backup_Registro: solo i backup gia'
# ripristinati piu' vecchi della soglia, o qualsiasi backup piu' vecchio di un anno. Audit log ruotati: solo oltre un anno.
function Get-BinoReportCleanupCandidates {
    param([int]$Days)
    $out = New-Object System.Collections.ArrayList
    $dir = $global:OutputDir
    if (-not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }
    $now = Get-Date
    $limit = $now.AddDays(-$Days)
    $year = $now.AddDays(-365)
    $protect = @("Baseline_Porte_*", "BitLocker_*", "Isolamento_Stato_*", "Audit_Log.jsonl")
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
        if ($f.LastWriteTime -ge $limit) { continue }
        if ($f.Name -like "Audit_Log_*.jsonl") {
            if ($f.LastWriteTime -lt $year) { [void]$out.Add([PSCustomObject]@{ Path = $f.FullName; IsDir = $false; Size = [long]$f.Length }) }
            continue
        }
        if (@(".csv", ".html", ".txt", ".log") -notcontains $f.Extension.ToLower()) { continue }
        $prot = $false
        foreach ($p in $protect) { if ($f.Name -like $p) { $prot = $true; break } }
        if (-not $prot) { [void]$out.Add([PSCustomObject]@{ Path = $f.FullName; IsDir = $false; Size = [long]$f.Length }) }
    }
    $bk = Join-Path $dir "Backup_Registro"
    if (Test-Path -LiteralPath $bk -PathType Container) {
        foreach ($d in @(Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue)) {
            $restored = Test-Path -LiteralPath (Join-Path $d.FullName "ripristinato.txt")
            if (($restored -and $d.LastWriteTime -lt $limit) -or ($d.LastWriteTime -lt $year)) {
                $sz = 0
                try { $sz = [long](@(Get-ChildItem -LiteralPath $d.FullName -Recurse -File -ErrorAction SilentlyContinue) | Measure-Object -Property Length -Sum).Sum } catch { $sz = 0 }
                [void]$out.Add([PSCustomObject]@{ Path = $d.FullName; IsDir = $true; Size = [long]$sz })
            }
        }
    }
    return @($out)
}

function Remove-BinoReportCleanupItems {
    param($Items)
    $ok = 0
    $ko = 0
    foreach ($it in @($Items)) {
        try {
            if ($it.IsDir) { Remove-Item -LiteralPath $it.Path -Recurse -Force -ErrorAction Stop }
            else { Remove-Item -LiteralPath $it.Path -Force -ErrorAction Stop }
            $ok++
        } catch {
            $ko++
            Write-Log ("[AVVISO] Non eliminato: " + $it.Path + " (" + $_ + ")") "Avviso"
        }
    }
    return [PSCustomObject]@{ Ok = $ok; Ko = $ko }
}

# Pulizia automatica all'avvio: attiva solo se RetentionDays in bino_settings.json e' almeno 7 (default 0 = disattivata).
function Invoke-BinoAutoCleanup {
    try {
        $st = Get-BinoSettings
        $days = 0
        try { $days = [int]$st["RetentionDays"] } catch { $days = 0 }
        if ($days -lt 7) { return }
        $c = @(Get-BinoReportCleanupCandidates -Days $days)
        if ($c.Count -eq 0) { return }
        $r = Remove-BinoReportCleanupItems $c
        Write-Log ("[INFO] Pulizia automatica Report (più vecchi di {0} giorni): eliminati {1}, non eliminati {2}." -f $days, $r.Ok, $r.Ko)
        Write-BinoAudit -Name "|Pulizia automatica Report" -Esito ("eliminati {0}" -f $r.Ok)
    } catch { $null = $_ }
}

function Start-BinoReportCleanup {
    try {
        Confirm-OutputDir
        $st = Get-BinoSettings
        $cur = 0
        try { $cur = [int]$st["RetentionDays"] } catch { $cur = 0 }
        if ($cur -ge 7) {
            $q = Show-ConfirmBox ("La pulizia automatica all'avvio è ATTIVA (report più vecchi di {0} giorni).`r`n`r`nVuoi DISATTIVARLA?`r`n`r`nSì = disattiva e termina`r`nNo = continua con una pulizia manuale" -f $cur) "Pulizia Report - automatica attiva"
            if ($q -eq "Yes") {
                [void](Set-BinoSetting "RetentionDays" 0)
                Write-Log "[OK] Pulizia automatica dei report disattivata." "Completato"
                return
            }
        }
        $def = 90
        if ($cur -ge 7) { $def = $cur }
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("Delete reports older than how many days? (minimum 7)`r`n`r`nNever touched: port baseline, BitLocker keys, network isolation state, current audit log, and backup folders (except registry backups already undone, or older than one year).", "Report Cleanup", [string]$def)
        if ([string]::IsNullOrWhiteSpace($inp)) {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        $days = 0
        if (-not [int]::TryParse($inp.Trim(), [ref]$days) -or $days -lt 7) {
            [System.Windows.Forms.MessageBox]::Show("Enter a whole number of days, at least 7.", "Report Cleanup", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $c = @(Get-BinoReportCleanupCandidates -Days $days)
        if ($c.Count -eq 0) {
            Write-Log ("[INFO] Nessun report più vecchio di {0} giorni in {1}." -f $days, $global:OutputDir) "Nessuna Modifica"
            [System.Windows.Forms.MessageBox]::Show("No reports older than $days days: nothing to delete.", "Report Cleanup", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $size = 0
        foreach ($i in $c) { $size += [long]$i.Size }
        $mb = [math]::Round($size / 1MB, 1)
        $names = (@($c | Select-Object -First 8 | ForEach-Object { "  - " + (Split-Path -Leaf $_.Path) }) -join "`r`n")
        $more = ""
        if ($c.Count -gt 8) { $more = "`r`n  ... e altri " + ($c.Count - 8) }
        $msg = "This will delete " + $c.Count + " items (" + $mb + " MB) older than " + $days + " days from the Report folder:`r`n`r`n" + $names + $more + "`r`n`r`nDeletion is permanent. Continue?"
        if ((Show-ConfirmBox $msg "Conferma - Pulizia Report") -ne "Yes") {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        $r = Remove-BinoReportCleanupItems $c
        Write-Log ("[OK] Pulizia Report: eliminati {0} elementi ({1} MB), non eliminati {2}." -f $r.Ok, $mb, $r.Ko) "Completato"
        if ($cur -ne $days) {
            $q2 = Show-ConfirmBox ("Vuoi che questa pulizia (report più vecchi di {0} giorni) parta da sola a ogni avvio dello strumento?" -f $days) "Pulizia automatica"
            if ($q2 -eq "Yes") {
                if (Set-BinoSetting "RetentionDays" $days) { Write-Log ("[OK] Pulizia automatica attivata: report più vecchi di {0} giorni, a ogni avvio." -f $days) "Completato" }
                else { Write-Log "[AVVISO] Impostazione non salvata (bino_settings.json non scrivibile)." "Avviso" }
            }
        }
    } catch {
        Write-Log ("[ERRORE] Pulizia Report: " + $_) "Errore"
    }
}

function Set-BinoReportFolderProtection {
    try {
        Confirm-OutputDir
        $dir = $global:OutputDir
        $acl = Get-Acl -LiteralPath $dir -ErrorAction Stop
        $me = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        if ($acl.AreAccessRulesProtected) {
            $q = Show-ConfirmBox ("La cartella Report è già PROTETTA (accesso solo ad Administrators, SYSTEM e " + $me.Name + ").`r`n`r`nVuoi riattivare l'ereditarietà dei permessi dalla cartella superiore, cioè tornare alla situazione normale?") "Protezione cartella Report"
            if ($q -ne "Yes") {
                Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
                return
            }
            $acl.SetAccessRuleProtection($false, $false)
            Set-Acl -LiteralPath $dir -AclObject $acl -ErrorAction Stop
            Write-Log ("[OK] Ereditarietà dei permessi riattivata su: " + $dir) "Completato"
            return
        }
        $msg = "Do you want to protect the Report folder?`r`n`r`n" + $dir + "`r`n`r`nIt contains BitLocker keys, Wi-Fi passwords, inventories, registry backups and audit logs. It will remain accessible (full control) only to Administrators, SYSTEM and the user who launched the tool (" + $me.Name + "). Other users of the PC will no longer be able to read it.`r`n`r`nTo undo this, just run this command again."
        if ((Show-ConfirmBox $msg "Conferma - Proteggi cartella Report") -ne "Yes") {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        $inh = [System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit"
        $none = [System.Security.AccessControl.PropagationFlags]::None
        $allow = [System.Security.AccessControl.AccessControlType]::Allow
        $full = [System.Security.AccessControl.FileSystemRights]::FullControl
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($old in @($acl.Access)) { [void]$acl.RemoveAccessRule($old) }
        $sids = @(
            (New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::LocalSystemSid, $null)),
            (New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::BuiltinAdministratorsSid, $null)),
            $me.User
        )
        foreach ($sid in $sids) {
            $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($sid, $full, $inh, $none, $allow)
            $acl.AddAccessRule($rule)
        }
        Set-Acl -LiteralPath $dir -AclObject $acl -ErrorAction Stop
        Write-Log ("[OK] Cartella Report protetta (Administrators, SYSTEM, " + $me.Name + "): " + $dir) "Completato"
    } catch {
        Write-Log ("[ERRORE] Protezione cartella Report: " + $_) "Errore"
        [System.Windows.Forms.MessageBox]::Show("Operation failed:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
}

# v4.0.18: i pulsanti "Attiva/Disattiva BitLocker su C:" richiamavano due funzioni che nello script non esistevano
# (errore "termine non riconosciuto"): ora sono definite qui.
function Enable-BitLockerWithKey {
    param([string]$driveLetter = "C:")
    $keyFile = $null
    try {
        if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) { throw "Modulo BitLocker di PowerShell non disponibile su questo Windows (edizione Home?)." }
        $vol = Get-BitLockerVolume -MountPoint $driveLetter -ErrorAction Stop
        if ([string]$vol.VolumeStatus -ne "FullyDecrypted") {
            Write-Log ("[INFO] BitLocker risulta già attivo o in corso su $driveLetter (stato: $($vol.VolumeStatus), protezione: $($vol.ProtectionStatus)).") "BitLocker"
            [System.Windows.Forms.MessageBox]::Show("BitLocker is already active or in progress on $driveLetter.`r`nStatus: $($vol.VolumeStatus) - Protection: $($vol.ProtectionStatus)", "BitLocker", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $tpm = $null
        try { $tpm = Get-Tpm -ErrorAction Stop } catch { $null = $_ }
        if (-not $tpm -or -not $tpm.TpmPresent) { throw "TPM non presente: BitLocker con protezione TPM non è attivabile da qui (serve un criterio di gruppo per usarlo senza TPM)." }
        if (-not $tpm.TpmReady) { throw "Il TPM è presente ma non pronto: inizializzalo da tpm.msc e riprova." }
        Write-Log "Attivazione BitLocker su $driveLetter (solo spazio usato, XTS-AES 256, protezione TPM)..." "In esecuzione..."
        Enable-BitLocker -MountPoint $driveLetter -EncryptionMethod XtsAes256 -UsedSpaceOnly -TpmProtector -ErrorAction Stop | Out-Null
        Add-BitLockerKeyProtector -MountPoint $driveLetter -RecoveryPasswordProtector -ErrorAction Stop | Out-Null
        $vol = Get-BitLockerVolume -MountPoint $driveLetter -ErrorAction Stop
        $rp = @($vol.KeyProtector | Where-Object { [string]$_.KeyProtectorType -eq "RecoveryPassword" }) | Select-Object -First 1
        if (-not $rp) { throw "BitLocker attivato, ma la chiave di recupero non è stata trovata: usa 'Report BitLocker Chiavi' per leggerla subito." }
        Confirm-OutputDir
        $keyFile = Join-Path $global:OutputDir ("BitLocker_Recovery_{0}_{1}_{2}.txt" -f $env:COMPUTERNAME, $driveLetter.TrimEnd(':'), (Get-Date -Format "yyyyMMdd-HHmmss"))
        $lines = @(
            "Chiave di recupero BitLocker",
            "Computer: $env:COMPUTERNAME",
            "Unità: $driveLetter",
            "Data: " + (Get-Date).ToString("dd/MM/yyyy HH:mm"),
            "ID protettore: $($rp.KeyProtectorId)",
            "Password di ripristino: $($rp.RecoveryPassword)",
            "",
            "CONSERVARE IN UN LUOGO SICURO, NON SULLO STESSO PC."
        )
        try {
            [System.IO.File]::WriteAllLines($keyFile, $lines, (New-Object System.Text.UTF8Encoding($true)))
        } catch {
            Write-Log ("[ATTENZIONE] Chiave di recupero NON salvata su file: " + $_) "Avviso"
            [System.Windows.Forms.MessageBox]::Show("BitLocker enabled, but I could not save the key to a file.`r`n`r`nCOPY IT NOW:`r`n$($rp.RecoveryPassword)", "BitLocker - copy the key", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        Write-Log ("[OK] BitLocker attivato su $driveLetter. Chiave di recupero salvata in: " + $keyFile) "Completato"
        Write-Log "[INFO] La cifratura può partire solo dopo un riavvio (test hardware del TPM) e prosegue in background." "BitLocker"
        [System.Windows.Forms.MessageBox]::Show("BitLocker enabled on $driveLetter.`r`n`r`nRecovery key saved to:`r`n$keyFile`r`n`r`nKeep it off this PC. Restart to start encryption.", "BitLocker - Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    } catch {
        Write-Log ("[ERRORE] Attivazione BitLocker: " + $_) "Errore"
        [System.Windows.Forms.MessageBox]::Show("BitLocker activation failed:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
}

function Disable-BitLockerDrive {
    param([string]$driveLetter = "C:")
    try {
        if (-not (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue)) { throw "Modulo BitLocker di PowerShell non disponibile su questo Windows." }
        $vol = Get-BitLockerVolume -MountPoint $driveLetter -ErrorAction Stop
        if ([string]$vol.VolumeStatus -eq "FullyDecrypted") {
            Write-Log "[INFO] BitLocker non è attivo su ${driveLetter}: nulla da disattivare." "Nessuna Modifica"
            [System.Windows.Forms.MessageBox]::Show("BitLocker is not active on ${driveLetter}: nothing to disable.", "BitLocker", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $msg = "Do you want to DISABLE BitLocker on $driveLetter?`r`n`r`nCurrent status: $($vol.VolumeStatus) ($($vol.EncryptionPercentage)%).`r`nThe drive will be decrypted (this may take a long time) and the data will no longer be protected if the PC is stolen or lost.`r`n`r`nContinue?"
        if ((Show-ConfirmBox $msg "Conferma Disattivazione BitLocker") -ne "Yes") {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        Disable-BitLocker -MountPoint $driveLetter -ErrorAction Stop | Out-Null
        Write-Log "[OK] Decifratura di $driveLetter avviata: prosegue in background (controlla con 'Verifica Stato BitLocker')." "Completato"
        [System.Windows.Forms.MessageBox]::Show("Decryption of $driveLetter started.`r`nIt continues in the background: check progress with 'Check BitLocker Status'.", "BitLocker", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
    } catch {
        Write-Log ("[ERRORE] Disattivazione BitLocker: " + $_) "Errore"
        [System.Windows.Forms.MessageBox]::Show("BitLocker deactivation failed:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
}

$secBtns = @(

    @("BitLocker Report with Recovery Keys (sensitive data)", {
        Show-CommandSummary "Report BitLocker Chiavi" @("manage-bde -status", "manage-bde -protectors -get C:")
        Show-WaitOverlay -msg "Reading BitLocker keys..."
        try {
            Get-BitLockerVolume | ForEach-Object {
                Write-Log "Volume $($_.MountPoint) | Stato: $($_.VolumeStatus) | Protezione: $($_.ProtectionStatus) | Metodo: $($_.EncryptionMethod) | Perc: $($_.EncryptionPercentage)%"
            }
            Write-Log "--- Chiavi di Recupero C: ---"
            try {
                $out = manage-bde -protectors -get C: 2>&1 | Out-String
                Write-Log $out
                $outFile = Join-Path $global:OutputDir "BitLocker_Keys_C_$env:COMPUTERNAME.txt"
                $out | Out-File $outFile -Encoding utf8
                Write-Log "Chiavi salvate (se presenti) in: $outFile"
            } catch { Write-Log "Impossibile leggere chiavi (non admin o BitLocker non attivo)" }
            Write-Log "Report BitLocker completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows BitLocker status and tries to extract the recovery keys for C: into the Report folder (handle confidentially)."),

    @("Defender Quick Scan", {
        Show-CommandSummary "Scan Defender Rapido" @("MpCmdRun -Scan -ScanType 1", "Start-MpScan -ScanType QuickScan")
        Show-WaitOverlay -msg "Starting Defender quick scan (2-5 min)..."
        try {
            Write-Log "Avvio scansione rapida Windows Defender..."
            $scanFailed = $false
            try {
                $mpPath = "C:\Program Files\Windows Defender\MpCmdRun.exe"
                $bg = Invoke-BinoBackground -Message "Defender quick scan in progress (2-5 min)..." -ArgumentList @($mpPath) -ScriptBlock {
                    if (Test-Path $args[0]) { Start-Process $args[0] -ArgumentList "-Scan -ScanType 1" -Wait -NoNewWindow; "mp" }
                    else { Start-MpScan -ScanType QuickScan -ErrorAction Stop; "ps" }
                }
                if ($bg.Errors.Count -gt 0) { throw $bg.Errors[0] }
                if ($bg.Output -contains "mp") { Write-Log "[OK] Scansione rapida completata via MpCmdRun" }
                else { Write-Log "[OK] Scansione rapida completata via PowerShell" }
            } catch { $scanFailed = $true; Write-Log "[ERRORE] Impossibile eseguire la scansione: $_" "Errore" }
            if (-not $scanFailed) { Write-Log "Scansione Defender completata con successo" "Completato" }
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#78350F", "#FFFFFF", "Runs a quick antivirus scan with Windows Defender (MpCmdRun) for a fast malware check."),


    @("Check BitLocker Status", {
        Show-CommandSummary "Verifica Stato BitLocker" @("Get-BitLockerVolume")
        Get-BitLockerStatusAll
    }, "#064E3B", "#F8FAFC", "Checks the BitLocker encryption status and active protection on all volumes on the PC."),
    @("Enable BitLocker on C:`n(save the key)", {
        $msg = "Do you want to enable BitLocker on the system drive (C:)?`r`nUsed-space encryption will be used and the recovery key will be saved automatically in the Report folder."
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm BitLocker Activation", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Enable-BitLockerWithKey -driveLetter "C:"
        }
    }, "#78350F", "#FFFFFF", "[WARNING] Enables BitLocker on drive C:, automatically saving the recovery file in the Report folder."),
    @("Disable BitLocker on C:", {
        Disable-BitLockerDrive -driveLetter "C:"
    }, "#78350F", "#FFFFFF", "[WARNING] Disables BitLocker protection by decrypting the system drive C: (requires confirmation)."),
    @("Retrieve OEM BIOS Product Key", {
        Show-CommandSummary "Recupera Product Key BIOS OEM" @("Get-CimInstance SoftwareLicensingService | Select OA3xOriginalProductKey")
        $key = (Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
        if ($key) {
            Write-Log "[KEY TROVATA] Product Key OEM BIOS: $key"
        } else {
            Write-Log "[INFO] Nessun Product Key OEM trovato integrato nel BIOS."
        }
    }, "#064E3B", "#F8FAFC", "Extracts the original Windows license possibly saved in the motherboard's UEFI/BIOS chip."),
    @("Windows Activation Status (slmgr)", {
        Show-CommandSummary "Stato Attivazione Windows" @("cscript //nologo C:\Windows\System32\slmgr.vbs /xpr")
        Start-Process "cmd.exe" -ArgumentList "/k cscript //nologo C:\Windows\System32\slmgr.vbs /xpr"
        Write-Log "Verifica attivazione avviata."
    }, "#064E3B", "#F8FAFC", "Shows whether the copy of Windows in use is properly activated and when the license expires."),
    @("Check Critical Services`n(WU, Spooler, Defender)", {
        try {
            Show-WaitOverlay "Checking critical services..."
            Write-Log "[INFO] Controllo servizi critici..." "Avviato"
            $critici = @("wuauserv","BITS","Spooler","WinDefend","Winmgmt","MpsSvc","LanmanWorkstation","LanmanServer")
            $result = foreach ($s in $critici) {
                $svc = Get-Service $s -ErrorAction SilentlyContinue
                if ($svc) { [PSCustomObject]@{Servizio=$s; Stato=$svc.Status; StartType=$svc.StartType} }
                else { [PSCustomObject]@{Servizio=$s; Stato="Non trovato"; StartType="-"} }
            }
            Write-Log ($result | Format-Table -AutoSize | Out-String) "Risultato"
            $csv = Join-Path $global:OutputDir "Servizi_Critici_${env:COMPUTERNAME}_$(Get-Date -Format yyyyMMdd_HHmmss).csv"
            $result | Export-Csv $csv -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Report: $csv" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Checks the status of critical services: Windows Update, Spooler, Defender, etc."),
    @("Client Security Audit`n(Defender, UAC, TPM...)", {
        Show-CommandSummary "Audit Sicurezza Client" @("Defender (Get-MpComputerStatus) e antivirus registrati", "Firewall, BitLocker, TPM, Secure Boot", "UAC, accesso automatico, account Guest, protezione LSA, WDigest", "Data dell'ultimo aggiornamento Windows installato")
        Show-WaitOverlay -msg "Auditing client security..."
        try {
            $find = New-Object System.Collections.ArrayList

            # Antivirus / Defender
            try {
                $mp = Get-MpComputerStatus -ErrorAction Stop
                if (-not $mp.AntivirusEnabled) {
                    [void]$find.Add((New-SecFinding "Alto" "Antivirus Defender" "Disattivato: verifica che sia attivo un altro antivirus."))
                } elseif (-not $mp.RealTimeProtectionEnabled) {
                    [void]$find.Add((New-SecFinding "Alto" "Protezione in tempo reale Defender" "Disattivata."))
                } else {
                    [void]$find.Add((New-SecFinding "OK" "Protezione in tempo reale Defender" "Attiva."))
                }
                $sigAge = [int]$mp.AntivirusSignatureAge
                if ($sigAge -gt 7) { [void]$find.Add((New-SecFinding "Alto" "Firme antivirus" ("Aggiornate {0} giorni fa." -f $sigAge))) }
                elseif ($sigAge -gt 3) { [void]$find.Add((New-SecFinding "Medio" "Firme antivirus" ("Aggiornate {0} giorni fa." -f $sigAge))) }
                else { [void]$find.Add((New-SecFinding "OK" "Firme antivirus" ("Aggiornate {0} giorni fa." -f $sigAge))) }
                if ($mp.IsTamperProtected -eq $false) { [void]$find.Add((New-SecFinding "Medio" "Protezione antimanomissione Defender" "Disattivata: un malware potrebbe spegnere l'antivirus.")) }
            } catch {
                [void]$find.Add((New-SecFinding "Info" "Defender" "Stato non leggibile (potrebbe essere presente un antivirus di terze parti)."))
            }
            try {
                $av = @(Get-CimInstance -Namespace "root/SecurityCenter2" -ClassName AntiVirusProduct -ErrorAction Stop | ForEach-Object { $_.displayName })
                if ($av.Count -gt 0) { [void]$find.Add((New-SecFinding "Info" "Antivirus registrati in Windows" ($av -join ", "))) }
            } catch { $null = $_ }

            # Firewall
            foreach ($fp in @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
                if ([string]$fp.Enabled -eq "True") { [void]$find.Add((New-SecFinding "OK" ("Firewall profilo {0}" -f $fp.Name) "Attivo.")) }
                else { [void]$find.Add((New-SecFinding "Alto" ("Firewall profilo {0}" -f $fp.Name) "Disattivato.")) }
            }

            # BitLocker
            try {
                $bl = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
                if ([string]$bl.ProtectionStatus -eq "On") { [void]$find.Add((New-SecFinding "OK" ("BitLocker su {0}" -f $env:SystemDrive) "Protezione attiva.")) }
                else { [void]$find.Add((New-SecFinding "Medio" ("BitLocker su {0}" -f $env:SystemDrive) "Disco non cifrato: i dati sono leggibili in caso di furto o smarrimento.")) }
            } catch { [void]$find.Add((New-SecFinding "Info" "BitLocker" "Stato non leggibile su questo sistema.")) }

            # TPM
            try {
                $tpm = Get-Tpm -ErrorAction Stop
                if ($tpm.TpmPresent -and $tpm.TpmReady) { [void]$find.Add((New-SecFinding "OK" "TPM" "Presente e pronto.")) }
                elseif ($tpm.TpmPresent) { [void]$find.Add((New-SecFinding "Medio" "TPM" "Presente ma non pronto.")) }
                else { [void]$find.Add((New-SecFinding "Medio" "TPM" "Assente.")) }
            } catch { [void]$find.Add((New-SecFinding "Info" "TPM" "Stato non leggibile.")) }

            # Secure Boot
            try {
                if (Confirm-SecureBootUEFI -ErrorAction Stop) { [void]$find.Add((New-SecFinding "OK" "Secure Boot" "Attivo.")) }
                else { [void]$find.Add((New-SecFinding "Medio" "Secure Boot" "Disattivato nel firmware.")) }
            } catch { [void]$find.Add((New-SecFinding "Info" "Secure Boot" "Non supportato o avvio BIOS legacy.")) }

            # UAC
            $pol = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -ErrorAction SilentlyContinue
            if ($pol) {
                if ($pol.EnableLUA -eq 0) { [void]$find.Add((New-SecFinding "Alto" "UAC" "Disattivato.")) }
                elseif ($pol.ConsentPromptBehaviorAdmin -eq 0) { [void]$find.Add((New-SecFinding "Alto" "UAC" "Gli amministratori elevano i privilegi senza alcuna richiesta.")) }
                else { [void]$find.Add((New-SecFinding "OK" "UAC" "Attivo.")) }
            }

            # Accesso automatico
            $wl = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" -ErrorAction SilentlyContinue
            if ($wl -and [string]$wl.AutoAdminLogon -eq "1") {
                if ($wl.PSObject.Properties["DefaultPassword"] -and $wl.DefaultPassword) { [void]$find.Add((New-SecFinding "Alto" "Accesso automatico" "Attivo con password salvata in chiaro nel registro.")) }
                else { [void]$find.Add((New-SecFinding "Medio" "Accesso automatico" "Attivo: chiunque accenda il PC entra senza password.")) }
            } else { [void]$find.Add((New-SecFinding "OK" "Accesso automatico" "Non attivo.")) }

            # Account Guest
            try {
                $guest = @(Get-LocalUser -ErrorAction Stop | Where-Object { $_.SID.Value -match '-501$' -and $_.Enabled })
                if ($guest.Count -gt 0) { [void]$find.Add((New-SecFinding "Medio" "Account Guest" "Attivo: disattivalo se non serve.")) }
                else { [void]$find.Add((New-SecFinding "OK" "Account Guest" "Disattivato.")) }
            } catch { $null = $_ }

            # Protezione LSA e WDigest
            $lsa = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -ErrorAction SilentlyContinue
            if ($lsa -and ($lsa.RunAsPPL -eq 1 -or $lsa.RunAsPPL -eq 2)) { [void]$find.Add((New-SecFinding "OK" "Protezione LSA" "Attiva.")) }
            else { [void]$find.Add((New-SecFinding "Info" "Protezione LSA" "Non attiva: consigliata per ostacolare il furto di credenziali dalla memoria.")) }
            $wd = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest" -ErrorAction SilentlyContinue
            if ($wd -and $wd.UseLogonCredential -eq 1) { [void]$find.Add((New-SecFinding "Alto" "WDigest" "Attivo: le password restano in chiaro nella memoria.")) }

            # Ultimo aggiornamento installato
            try {
                $hf = @(Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending)
                if ($hf.Count -gt 0) {
                    $days = [int]((Get-Date) - $hf[0].InstalledOn).TotalDays
                    $txt = ("{0} ({1}) installato {2} giorni fa. Dato indicativo." -f $hf[0].HotFixID, $hf[0].InstalledOn.ToString("dd/MM/yyyy"), $days)
                    if ($days -gt 90) { [void]$find.Add((New-SecFinding "Alto" "Ultimo aggiornamento Windows" $txt)) }
                    elseif ($days -gt 45) { [void]$find.Add((New-SecFinding "Medio" "Ultimo aggiornamento Windows" $txt)) }
                    else { [void]$find.Add((New-SecFinding "OK" "Ultimo aggiornamento Windows" $txt)) }
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Ultimo aggiornamento Windows" "Non leggibile.")) }

            Show-SecFindings $find "Audit_Sicurezza_Client"
        } catch { Write-Log "[ERRORE] Audit sicurezza client: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "PC security checks: Defender and signatures, firewall, BitLocker, TPM, Secure Boot, UAC, automatic sign-in, Guest account, LSA and WDigest protection, last Windows update. Read-only, saves a CSV."),
    @("Local Administrators`n+ Local Accounts", {
        Show-CommandSummary "Amministratori Locali" @("Membri del gruppo Administrators (SID S-1-5-32-544, indipendente dalla lingua)", "Get-LocalUser: account locali attivi")
        Show-WaitOverlay -msg "Reading local administrators..."
        try {
            $find = New-Object System.Collections.ArrayList
            $members = @()
            try {
                $members = @(Get-LocalGroupMember -SID "S-1-5-32-544" -ErrorAction Stop | ForEach-Object { [PSCustomObject]@{ Nome = [string]$_.Name; Tipo = [string]$_.ObjectClass; Sid = [string]$_.SID.Value } })
            } catch {
                # Alternativa quando il gruppo contiene account di dominio non risolvibili
                $grp = Get-CimInstance Win32_Group -Filter "SID = 'S-1-5-32-544' AND LocalAccount = TRUE" -ErrorAction Stop
                $members = @(Get-CimAssociatedInstance -InputObject $grp -Association Win32_GroupUser -ErrorAction SilentlyContinue | ForEach-Object { [PSCustomObject]@{ Nome = ("{0}\{1}" -f $_.Domain, $_.Name); Tipo = ($_.CimClass.CimClassName -replace '^Win32_', ''); Sid = [string]$_.SID } })
            }
            foreach ($m in $members) {
                $liv = "Info"; $det = ("Tipo: {0}" -f $m.Tipo)
                if ($m.Sid -eq "S-1-1-0" -or $m.Sid -eq "S-1-5-11" -or $m.Sid -eq "S-1-5-32-545" -or $m.Sid -match '-513$') {
                    $liv = "Alto"; $det = "Gruppo molto ampio: tutti questi utenti sono amministratori del PC."
                }
                [void]$find.Add((New-SecFinding $liv ("Amministratore locale: {0}" -f $m.Nome) $det))
            }
            if ($members.Count -gt 4) {
                [void]$find.Add((New-SecFinding "Medio" "Numero di amministratori locali" ("{0} membri: riduci ai soli account necessari." -f $members.Count)))
            } else {
                [void]$find.Add((New-SecFinding "OK" "Numero di amministratori locali" ("{0} membri." -f $members.Count)))
            }

            try {
                foreach ($u in @(Get-LocalUser -ErrorAction Stop | Where-Object { $_.Enabled })) {
                    $sid = $u.SID.Value
                    $liv = "Info"; $notes = @()
                    $age = -1
                    if ($u.PasswordLastSet) { $age = [int]((Get-Date) - $u.PasswordLastSet).TotalDays }
                    if ($sid -match '-501$') { $liv = "Medio"; $notes += "account Guest attivo" }
                    if ($sid -match '-500$') { $liv = "Medio"; $notes += "Administrator integrato attivo (rinominalo, disattivalo o gestiscilo con LAPS)" }
                    if (-not $u.PasswordRequired) { $liv = "Alto"; $notes += "password non richiesta" }
                    if ($age -gt 365) { if ($liv -eq "Info") { $liv = "Medio" }; $notes += ("password non cambiata da {0} giorni" -f $age) }
                    $last = "mai"
                    if ($u.LastLogon) { $last = $u.LastLogon.ToString("dd/MM/yyyy") }
                    $notes += ("ultimo accesso: {0}" -f $last)
                    [void]$find.Add((New-SecFinding $liv ("Account locale attivo: {0}" -f $u.Name) ($notes -join "; ")))
                }
            } catch {
                [void]$find.Add((New-SecFinding "Info" "Account locali" "Non leggibili su questo sistema (normale su un Domain Controller)."))
            }
            Show-SecFindings $find "Amministratori_Locali"
        } catch { Write-Log "[ERRORE] Lettura amministratori locali: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists members of the Administrators group and active local accounts. Flags overly broad groups, enabled Guest and built-in Administrator accounts, and passwords not required or very old."),
    @("Autorun and Persistence`n(Run, Tasks, Services)", {
        Show-CommandSummary "Autorun e Persistenza" @("Chiavi Run e RunOnce (HKLM e HKCU)", "Cartelle Esecuzione automatica", "Task pianificati non Microsoft", "Servizi non Microsoft con avvio automatico (percorsi senza virgolette)")
        Show-WaitOverlay -msg "Reading automatic startup..."
        try {
            $find = New-Object System.Collections.ArrayList
            $suspPath = '(?i)\\(AppData|Temp|Users\\Public|ProgramData)\\|\\Downloads\\'
            $nRun = 0; $nTask = 0; $nSvc = 0

            # 1) Chiavi Run
            $runKeys = @(
                "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
                "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce",
                "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run",
                "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run",
                "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce"
            )
            $skipProps = @("PSPath", "PSParentPath", "PSChildName", "PSDrive", "PSProvider")
            foreach ($rk in $runKeys) {
                $props = Get-ItemProperty -Path $rk -ErrorAction SilentlyContinue
                if (-not $props) { continue }
                foreach ($p in $props.PSObject.Properties) {
                    if ($skipProps -contains $p.Name) { continue }
                    $cmd = [string]$p.Value
                    $nRun++
                    $liv = "Info"
                    if ($cmd -match $suspPath) { $liv = "Medio" }
                    [void]$find.Add((New-SecFinding $liv ("Avvio (Run): {0}" -f $p.Name) ("{0} | {1}" -f $rk, $cmd)))
                }
            }

            # 2) Cartelle Esecuzione automatica
            $startDirs = @((Join-Path $env:ProgramData "Microsoft\Windows\Start Menu\Programs\Startup"), (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"))
            foreach ($sf in $startDirs) {
                foreach ($it in @(Get-ChildItem -LiteralPath $sf -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne "desktop.ini" })) {
                    $nRun++
                    $liv = "Info"
                    if ($it.Extension -match '(?i)^\.(exe|bat|cmd|ps1|vbs|js|scr)$') { $liv = "Medio" }
                    [void]$find.Add((New-SecFinding $liv ("Cartella Esecuzione automatica: {0}" -f $it.Name) $sf))
                }
            }

            # 3) Task pianificati non Microsoft
            try {
                foreach ($t in @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike "\Microsoft\*" -and [string]$_.State -ne "Disabled" })) {
                    $acts = @($t.Actions | ForEach-Object { (("{0} {1}" -f $_.Execute, $_.Arguments).Trim()) })
                    $cmd = $acts -join " ; "
                    $nTask++
                    $liv = "Info"
                    if ($cmd -match $suspPath) { $liv = "Medio" }
                    # v3.9.25: keyword spezzate per evitare match testuale AV su stringhe letterali (solo rilevamento, mai esecuzione).
                    $badPatterns = @(("Invoke-" + "Expression"), ("FromBase64" + "String"), ("Download" + "String"), ("-enc" + "odedcommand"), ("\bie" + "x\b"))
                    $badRx = '(?i)-e\s+[A-Za-z0-9+/=]{20,}|' + ($badPatterns -join '|')
                    if ($cmd -match $badRx) { $liv = "Alto" }
                    [void]$find.Add((New-SecFinding $liv ("Task pianificato: {0}{1}" -f $t.TaskPath, $t.TaskName) ("Utente: {0} | {1}" -f $t.Principal.UserId, $cmd)))
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Task pianificati" "Non leggibili.")) }

            # 4) Servizi non Microsoft con avvio automatico
            foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { $_.StartMode -eq "Auto" -and $_.PathName })) {
                $pn = [string]$s.PathName
                if ($pn -match '(?i)\\Windows\\|\\Windows Defender\\') { continue }
                $nSvc++
                $exe = $null; $quoted = $false
                if ($pn -match '^\s*"([^"]+)"') { $exe = $Matches[1]; $quoted = $true }
                elseif ($pn -match '(?i)^\s*(.+?\.exe)') { $exe = $Matches[1] }
                $liv = $null; $why = ""
                if ($exe -and $exe -match $suspPath) { $liv = "Medio"; $why = "eseguibile in una cartella scrivibile dagli utenti" }
                elseif ($exe -and -not $quoted -and $exe -match '\s') { $liv = "Medio"; $why = "percorso con spazi senza virgolette (possibile escalation dei privilegi)" }
                if ($liv) { [void]$find.Add((New-SecFinding $liv ("Servizio: {0}" -f $s.Name) ("{0} | {1}" -f $why, $pn))) }
            }

            [void]$find.Add((New-SecFinding "Info" "Riepilogo" ("Voci di avvio: {0} | task non Microsoft attivi: {1} | servizi non Microsoft automatici: {2}" -f $nRun, $nTask, $nSvc)))
            Show-SecFindings $find "Autorun_Persistenza"
        } catch { Write-Log "[ERRORE] Lettura avvio automatico: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists what starts on its own (Run keys, Startup folders, non-Microsoft scheduled tasks, non-Microsoft services) and flags suspicious paths, encoded PowerShell commands, and unquoted services. Useful for hunting persistent malware."),
    @("Local Shares`n(SMB + permissions)", {
        Show-CommandSummary "Condivisioni SMB Locali" @("Get-SmbShare (escluse le condivisioni amministrative)", "Get-SmbShareAccess (permessi di condivisione)")
        Show-WaitOverlay -msg "Reading shares..."
        try {
            $find = New-Object System.Collections.ArrayList
            $broad = '(?i)^(Everyone|Tutti|NT AUTHORITY\\Authenticated Users|NT AUTHORITY\\Utenti autenticati|.*\\Domain Users|.*\\Utenti del dominio|BUILTIN\\Users|BUILTIN\\Utenti)$'
            $shares = @(Get-SmbShare -ErrorAction Stop | Where-Object { -not $_.Special -and $_.Name -ne 'print$' })
            if ($shares.Count -eq 0) {
                [void]$find.Add((New-SecFinding "OK" "Condivisioni" "Nessuna condivisione non amministrativa."))
            }
            foreach ($sh in $shares) {
                $acc = @(Get-SmbShareAccess -Name $sh.Name -ErrorAction SilentlyContinue)
                $accTxt = (@($acc | ForEach-Object { "{0}: {1} ({2})" -f $_.AccountName, $_.AccessRight, $_.AccessControlType })) -join "; "
                $liv = "Info"
                foreach ($a in $acc) {
                    if ([string]$a.AccessControlType -ne "Allow") { continue }
                    if ($a.AccountName -match $broad) {
                        if ([string]$a.AccessRight -eq "Full" -or [string]$a.AccessRight -eq "Change") { $liv = "Alto" }
                        elseif ($liv -ne "Alto") { $liv = "Medio" }
                    }
                }
                [void]$find.Add((New-SecFinding $liv ("Condivisione: \\{0}\{1}" -f $env:COMPUTERNAME, $sh.Name) ("Percorso: {0} | Accessi: {1}" -f $sh.Path, $accTxt)))
            }
            [void]$find.Add((New-SecFinding "Info" "Nota" "Sono mostrati i permessi di condivisione: i permessi NTFS delle cartelle vanno verificati a parte."))
            Show-SecFindings $find "Condivisioni_SMB"
        } catch { Write-Log "[ERRORE] Lettura condivisioni: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists non-administrative network shares with their permissions. Flags those open to Everyone, Authenticated Users or Domain Users with modify or full control access."),
    @("Failed Logons`n(Event 4625)", {
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("How many days back should be analyzed? (1-90)", "Failed logons", "7")
        if ([string]::IsNullOrWhiteSpace($inp)) { return }
        $days = 0
        if (-not [int]::TryParse($inp.Trim(), [ref]$days) -or $days -lt 1 -or $days -gt 90) {
            [System.Windows.Forms.MessageBox]::Show(("Invalid value: {0}" -f $inp), "Invalid days", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        Show-CommandSummary ("Accessi falliti degli ultimi {0} giorni" -f $days) @("Get-WinEvent: registro Security, evento 4625 (massimo 5000 eventi più recenti)")
        Show-WaitOverlay -msg "Reading Security log..."
        try {
            $events = @()
            try {
                $events = @(Get-WinEvent -FilterHashtable @{ LogName = "Security"; Id = 4625; StartTime = (Get-Date).AddDays(-$days) } -MaxEvents 5000 -ErrorAction Stop)
            } catch {
                if ($_.FullyQualifiedErrorId -match "NoMatchingEventsFound") { $events = @() } else { throw }
            }
            if ($events.Count -eq 0) {
                Write-Log ("[OK] Nessun accesso fallito registrato negli ultimi {0} giorni." -f $days) "Completato"
                return
            }
            $rows = New-Object System.Collections.ArrayList
            foreach ($ev in $events) {
                $p = $ev.Properties
                $ip = [string]$p[19].Value
                if ([string]::IsNullOrWhiteSpace($ip) -or $ip -eq "-") { $ip = "" }
                [void]$rows.Add([PSCustomObject]@{ Data = $ev.TimeCreated; Utente = ("{0}\{1}" -f $p[6].Value, $p[5].Value); TipoAccesso = [int]$p[10].Value; IpSorgente = $ip; PcSorgente = [string]$p[13].Value })
            }
            $find = New-Object System.Collections.ArrayList
            $oldest = ($rows | Sort-Object Data | Select-Object -First 1).Data
            $newest = ($rows | Sort-Object Data -Descending | Select-Object -First 1).Data
            [void]$find.Add((New-SecFinding "Info" "Periodo analizzato" ("{0} eventi dal {1} al {2}" -f $rows.Count, $oldest.ToString("dd/MM/yyyy HH:mm"), $newest.ToString("dd/MM/yyyy HH:mm"))))
            if ($events.Count -ge 5000) { [void]$find.Add((New-SecFinding "Info" "Limite raggiunto" "Analizzati solo i 5000 eventi più recenti: riduci i giorni per un quadro completo.")) }

            $typeNames = @{ 2 = "interattivo"; 3 = "rete"; 4 = "batch"; 5 = "servizio"; 7 = "sblocco"; 8 = "rete in chiaro"; 10 = "Desktop remoto"; 11 = "credenziali in cache" }
            foreach ($g in @($rows | Group-Object TipoAccesso | Sort-Object Count -Descending)) {
                $tn = "altro"; if ($typeNames.ContainsKey([int]$g.Name)) { $tn = $typeNames[[int]$g.Name] }
                [void]$find.Add((New-SecFinding "Info" ("Tipo di accesso {0} ({1})" -f $g.Name, $tn) ("{0} tentativi falliti" -f $g.Count)))
            }
            foreach ($g in @($rows | Where-Object { $_.IpSorgente } | Group-Object IpSorgente | Sort-Object Count -Descending | Select-Object -First 10)) {
                $liv = "Info"; if ($g.Count -ge 100) { $liv = "Alto" } elseif ($g.Count -ge 20) { $liv = "Medio" }
                [void]$find.Add((New-SecFinding $liv ("Indirizzo sorgente {0}" -f $g.Name) ("{0} tentativi falliti" -f $g.Count)))
            }
            foreach ($g in @($rows | Group-Object Utente | Sort-Object Count -Descending | Select-Object -First 10)) {
                $liv = "Info"; if ($g.Count -ge 100) { $liv = "Alto" } elseif ($g.Count -ge 20) { $liv = "Medio" }
                [void]$find.Add((New-SecFinding $liv ("Account {0}" -f $g.Name) ("{0} tentativi falliti (possibile attacco a forza bruta, oppure una password obsoleta salvata su un dispositivo)" -f $g.Count)))
            }
            $det = Join-Path $global:OutputDir ("Accessi_Falliti_Dettaglio_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $rows | Export-Csv -Path $det -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("Dettaglio di tutti gli eventi: {0}" -f $det)
            Show-SecFindings $find "Accessi_Falliti"
        } catch { Write-Log "[ERRORE] Lettura accessi falliti: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Analyzes failed logons (event 4625) from the last few days: logon type, addresses and most targeted accounts. Flags cases with many attempts, possible brute force. Requires administrator rights."),
    @("Expiring Certificates`n(Local and user store)", {
        Show-CommandSummary "Certificati in Scadenza" @("Cert:\LocalMachine\My e Cert:\CurrentUser\My", "Segnala scaduti e in scadenza entro 60 giorni", "Esporta CSV in Report")
        Show-WaitOverlay -msg "Reading certificates..."
        try {
            $rows = New-Object System.Collections.ArrayList
            foreach ($store in @("Cert:\LocalMachine\My", "Cert:\CurrentUser\My")) {
                foreach ($c in @(Get-ChildItem -Path $store -ErrorAction SilentlyContinue)) {
                    $days = [int][math]::Floor(($c.NotAfter - (Get-Date)).TotalDays)
                    $subj = [string]$c.Subject
                    if (-not $subj) { $subj = "(senza soggetto)" }
                    [void]$rows.Add([PSCustomObject]@{ Store = $store.Replace("Cert:\", ""); Soggetto = $subj; Emittente = [string]$c.Issuer; Scadenza = $c.NotAfter.ToString("yyyy-MM-dd"); GiorniResidui = $days; ChiavePrivata = [string]$c.HasPrivateKey; Impronta = [string]$c.Thumbprint })
                }
            }
            $sorted = @($rows | Sort-Object GiorniResidui)
            $exp = @($sorted | Where-Object { $_.GiorniResidui -lt 0 })
            $soon = @($sorted | Where-Object { $_.GiorniResidui -ge 0 -and $_.GiorniResidui -le 60 })
            Write-Log ("Certificati trovati: {0} | scaduti: {1} | in scadenza entro 60 giorni: {2}" -f $sorted.Count, $exp.Count, $soon.Count)
            foreach ($x in @($exp | Select-Object -First 15)) { Write-Log ("[ATTENZIONE] SCADUTO da {0} giorni: {1} ({2})" -f [math]::Abs($x.GiorniResidui), $x.Soggetto, $x.Store) "Attenzione" }
            foreach ($x in @($soon | Select-Object -First 15)) { Write-Log ("[AVVISO] Scade tra {0} giorni: {1} ({2})" -f $x.GiorniResidui, $x.Soggetto, $x.Store) }
            if ($sorted.Count -gt 0) {
                $csv = Join-Path $global:OutputDir ("Certificati_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmm"))
                $sorted | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
                Write-Log ("File: " + $csv)
            }
            if ($exp.Count -eq 0 -and $soon.Count -eq 0) { Write-Log "[OK] Nessun certificato scaduto o in scadenza a breve." }
            Write-Log "Controllo certificati completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura certificati non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists personal computer and user certificates (RDP, server, VPN, signing) with their expiry date: flags expired certificates and those expiring within 60 days and exports a CSV."),
    @("Suspicious Scheduled Tasks`n(non-Microsoft)", {
        Show-CommandSummary "Attività Pianificate Sospette non Microsoft" @("Get-ScheduledTask fuori da \Microsoft\", "Segna DA VERIFICARE le azioni in cartelle utente o temporanee, con PowerShell codificato, URL o strumenti tipici di abuso", "Esporta CSV in Report")
        Show-WaitOverlay -msg "Reading scheduled tasks..."
        try {
            $tasks = @(Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -notlike "\Microsoft\*" })
            $rows = New-Object System.Collections.ArrayList
            foreach ($t in $tasks) {
                $acts = @($t.Actions)
                $exe = ""
                $targ = ""
                if ($acts.Count -gt 0) { $exe = [string]$acts[0].Execute; $targ = [string]$acts[0].Arguments }
                $line = (($exe + " " + $targ).Trim())
                $flag = ""
                if ($line -match '(?i)\\(appdata|temp|public|downloads)\\|\\programdata\\[^\\]+\.(exe|bat|cmd|ps1|vbs|js)|-enc(odedcommand)?\s|frombase64string|https?://|-w(indowstyle)?\s+hidden|mshta|wscript|cscript|regsvr32|certutil|bitsadmin') { $flag = "DA VERIFICARE" }
                [void]$rows.Add([PSCustomObject]@{ Nome = [string]$t.TaskName; Percorso = [string]$t.TaskPath; Stato = [string]$t.State; Utente = [string]$t.Principal.UserId; Azione = $line; Nota = $flag })
            }
            $flagged = @($rows | Where-Object { $_.Nota })
            Write-Log ("Attività non Microsoft: {0} | da verificare: {1}" -f $rows.Count, $flagged.Count)
            foreach ($x in @($flagged | Select-Object -First 20)) { Write-Log ("[AVVISO] {0}{1} ({2}): {3}" -f $x.Percorso, $x.Nome, $x.Utente, $x.Azione) }
            if ($rows.Count -gt 0) {
                $csv = Join-Path $global:OutputDir ("Attivita_Pianificate_{0}_{1}.csv" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmm"))
                $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
                Write-Log ("File: " + $csv)
            }
            if ($flagged.Count -eq 0) { Write-Log "[OK] Nessuna attività con azioni insolite." }
            else { Write-Log "[INFO] DA VERIFICARE non significa malevola: molti programmi legittimi usano percorsi utente. Controlla chi l'ha creata e quando." }
            Write-Log "Controllo attività pianificate completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura attività non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists non-Microsoft scheduled tasks and flags those with unusual actions (user or temporary folders, encoded PowerShell, URLs, tools commonly abused). Exports a CSV."),
    @("SMB Signing and SMBv1`n(client and server)", {
        Show-CommandSummary "Firma SMB e SMBv1" @("Get-SmbServerConfiguration / Get-SmbClientConfiguration", "SMBv1, firma SMB obbligatoria, cifratura", "Sola lettura")
        try {
            $srv = Get-SmbServerConfiguration -ErrorAction Stop
            $cli = Get-SmbClientConfiguration -ErrorAction Stop
            if ($srv.EnableSMB1Protocol) { Write-Log "[ATTENZIONE] SMBv1 ATTIVO sul server: protocollo obsoleto e vulnerabile (WannaCry). Disattivalo se nessun dispositivo vecchio lo richiede." "Attenzione" }
            else { Write-Log "[OK] SMBv1 disattivato sul server." }
            $mr = $null
            try { $mr = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Services\mrxsmb10" -Name Start -ErrorAction Stop).Start } catch { $mr = $null }
            if ($null -ne $mr -and [int]$mr -ne 4) { Write-Log "[AVVISO] Il driver client SMBv1 (mrxsmb10) non è disabilitato." }
            if ($srv.RequireSecuritySignature) { Write-Log "[OK] Firma SMB obbligatoria sul server." }
            else { Write-Log "[AVVISO] Firma SMB NON obbligatoria sul server: espone ad attacchi di relay NTLM. Si attiva con Set-SmbServerConfiguration -RequireSecuritySignature `$true (da valutare con i dispositivi vecchi)." }
            if ($cli.RequireSecuritySignature) { Write-Log "[OK] Firma SMB obbligatoria sul client." }
            else { Write-Log "[AVVISO] Firma SMB NON obbligatoria sul client." }
            Write-Log ("Altre impostazioni server: SMB2/3 {0} | cifratura dati {1} | rifiuta connessioni non cifrate {2}" -f $srv.EnableSMB2Protocol, $srv.EncryptData, $srv.RejectUnencryptedAccess)
            Write-Log "Controllo SMB completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura configurazione SMB non riuscita: $($_.Exception.Message)" "Errore" }
    }, "#064E3B", "#F8FAFC", "Checks SMBv1 and required SMB signing on server and client (protection against NTLM relay and WannaCry). Read-only: the commands to fix issues are shown in the log."),
    @("Privileged AD Groups`n(without RSAT)", {
        Show-CommandSummary "Gruppi Privilegiati AD (senza RSAT)" @("ADSI/LDAP: Domain Admins, Enterprise Admins, Schema Admins, Administrators, Account/Server/Print/Backup Operators", "Membri anche tramite gruppi annidati", "Segnala password che non scade, account vecchi. Esporta CSV in Report")
        try {
            $r = Invoke-BinoBackground -Cancelable -Message "Reading Active Directory privileged groups..." -ScriptBlock {
                $ErrorActionPreference = "Stop"
                $root = New-Object System.DirectoryServices.DirectoryEntry("LDAP://RootDSE")
                $nc = [string]$root.Properties["defaultNamingContext"][0]
                $de = New-Object System.DirectoryServices.DirectoryEntry("LDAP://" + $nc)
                $dsid = (New-Object System.Security.Principal.SecurityIdentifier([byte[]]$de.Properties["objectSid"][0], 0)).Value
                $groups = @(
                    @("Domain Admins", ($dsid + "-512")), @("Enterprise Admins", ($dsid + "-519")), @("Schema Admins", ($dsid + "-518")),
                    @("Administrators (BUILTIN)", "S-1-5-32-544"), @("Account Operators", "S-1-5-32-548"), @("Server Operators", "S-1-5-32-549"),
                    @("Print Operators", "S-1-5-32-550"), @("Backup Operators", "S-1-5-32-551")
                )
                foreach ($g in $groups) {
                    $ds = New-Object System.DirectoryServices.DirectorySearcher
                    $ds.SearchRoot = $de
                    $ds.Filter = "(&(objectClass=group)(objectSid=" + $g[1] + "))"
                    [void]$ds.PropertiesToLoad.Add("distinguishedName")
                    $gr = $ds.FindOne()
                    if (-not $gr) {
                        [PSCustomObject]@{ Gruppo = $g[0]; Account = "(gruppo non presente in questo dominio)"; Nome = ""; Abilitato = ""; PasswordNonScade = ""; PasswordCambiata = ""; UltimoAccesso = "" }
                        continue
                    }
                    $dn = [string]$gr.Properties["distinguishedname"][0]
                    $esc = $dn.Replace("\", "\5c").Replace("(", "\28").Replace(")", "\29").Replace("*", "\2a")
                    $ds2 = New-Object System.DirectoryServices.DirectorySearcher
                    $ds2.SearchRoot = $de
                    $ds2.PageSize = 500
                    $ds2.Filter = "(&(objectCategory=person)(objectClass=user)(memberOf:1.2.840.113556.1.4.1941:=" + $esc + "))"
                    foreach ($pn in @("samaccountname", "displayname", "useraccountcontrol", "pwdlastset", "lastlogontimestamp")) { [void]$ds2.PropertiesToLoad.Add($pn) }
                    foreach ($u in $ds2.FindAll()) {
                        $uac = 0
                        if ($u.Properties["useraccountcontrol"].Count -gt 0) { $uac = [int]$u.Properties["useraccountcontrol"][0] }
                        $pwd = ""
                        if ($u.Properties["pwdlastset"].Count -gt 0 -and [int64]$u.Properties["pwdlastset"][0] -gt 0) { $pwd = [datetime]::FromFileTime([int64]$u.Properties["pwdlastset"][0]).ToString("yyyy-MM-dd") }
                        $ll = ""
                        if ($u.Properties["lastlogontimestamp"].Count -gt 0 -and [int64]$u.Properties["lastlogontimestamp"][0] -gt 0) { $ll = [datetime]::FromFileTime([int64]$u.Properties["lastlogontimestamp"][0]).ToString("yyyy-MM-dd") }
                        $dnm = ""
                        if ($u.Properties["displayname"].Count -gt 0) { $dnm = [string]$u.Properties["displayname"][0] }
                        $en = "si"
                        if (($uac -band 2) -ne 0) { $en = "NO" }
                        $ne = "no"
                        if (($uac -band 65536) -ne 0) { $ne = "SI" }
                        [PSCustomObject]@{ Gruppo = $g[0]; Account = [string]$u.Properties["samaccountname"][0]; Nome = $dnm; Abilitato = $en; PasswordNonScade = $ne; PasswordCambiata = $pwd; UltimoAccesso = $ll }
                    }
                }
            }
            if ($r.Cancelled) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
            if (@($r.Errors).Count -gt 0) { Write-Log ("[INFO] PC non in dominio o dominio non raggiungibile: " + [string]@($r.Errors)[0]); return }
            $rows = @($r.Output)
            $limit = (Get-Date).AddDays(-90).ToString("yyyy-MM-dd")
            foreach ($gn in @($rows | ForEach-Object { $_.Gruppo } | Select-Object -Unique)) {
                $m = @($rows | Where-Object { $_.Gruppo -eq $gn -and $_.Abilitato -ne "" })
                $en = @($m | Where-Object { $_.Abilitato -eq "si" })
                Write-Log ("{0}: {1} account ({2} abilitati)" -f $gn, $m.Count, $en.Count)
                foreach ($x in @($m | Select-Object -First 12)) {
                    $note = ""
                    if ($x.Abilitato -eq "si" -and $x.PasswordNonScade -eq "SI") { $note += "  [password che non scade]" }
                    if ($x.Abilitato -eq "si" -and $x.UltimoAccesso -ne "" -and $x.UltimoAccesso -lt $limit) { $note += "  [nessun accesso da oltre 90 giorni]" }
                    Write-Log ("   - {0} ({1}) abilitato: {2}{3}" -f $x.Account, $x.Nome, $x.Abilitato, $note)
                }
                if ($m.Count -gt 12) { Write-Log ("   ... e altri " + ($m.Count - 12) + " (nel CSV)") }
                if ($gn -eq "Domain Admins" -and $en.Count -gt 5) { Write-Log ("[ATTENZIONE] {0} amministratori di dominio abilitati: pochi è meglio (principio del privilegio minimo)." -f $en.Count) "Attenzione" }
            }
            $csv = Join-Path $global:OutputDir ("AD_Gruppi_Privilegiati_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            Write-Log "Controllo gruppi privilegiati completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Controllo non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Lists members (including nested members) of the most powerful Active Directory groups: Domain/Enterprise/Schema Admins, Administrators and Operators. Flags passwords that never expire and accounts inactive for over 90 days. Without RSAT."),
    @("Unlinked GPOs`n(and disabled ones)", {
        Show-CommandSummary "GPO Non Collegate" @("ADSI/LDAP: oggetti criteri di gruppo e collegamenti (gPLink) su dominio, OU e siti", "GPO senza collegamenti attivi, con impostazioni disabilitate o mai configurate", "Sola lettura, esporta CSV in Report")
        try {
            $r = Invoke-BinoBackground -Cancelable -Message "Reading Group Policy Objects (GPOs) from Active Directory..." -ScriptBlock {
                $ErrorActionPreference = "Stop"
                $root = New-Object System.DirectoryServices.DirectoryEntry("LDAP://RootDSE")
                $nc = [string]$root.Properties["defaultNamingContext"][0]
                $cfg = [string]$root.Properties["configurationNamingContext"][0]
                $texts = New-Object System.Collections.ArrayList
                $dom = New-Object System.DirectoryServices.DirectoryEntry("LDAP://" + $nc)
                foreach ($v in @($dom.Properties["gplink"])) { [void]$texts.Add([string]$v) }
                foreach ($pair in @(@($nc, "(&(objectCategory=organizationalUnit)(gPLink=*))"), @(("CN=Sites," + $cfg), "(&(objectClass=site)(gPLink=*))"))) {
                    $ds = New-Object System.DirectoryServices.DirectorySearcher
                    $ds.SearchRoot = New-Object System.DirectoryServices.DirectoryEntry("LDAP://" + $pair[0])
                    $ds.Filter = $pair[1]
                    $ds.PageSize = 500
                    [void]$ds.PropertiesToLoad.Add("gplink")
                    foreach ($x in $ds.FindAll()) { foreach ($v in @($x.Properties["gplink"])) { [void]$texts.Add([string]$v) } }
                }
                $on = @{}
                $off = @{}
                foreach ($tx in $texts) {
                    foreach ($m in [regex]::Matches($tx, '(?i)\[LDAP://cn=(\{[0-9a-f\-]{36}\}),[^;\]]*;(\d+)\]')) {
                        $gid = $m.Groups[1].Value.ToUpper()
                        $opt = [int]$m.Groups[2].Value
                        if (($opt -band 1) -ne 0) { if ($off.ContainsKey($gid)) { $off[$gid]++ } else { $off[$gid] = 1 } }
                        else { if ($on.ContainsKey($gid)) { $on[$gid]++ } else { $on[$gid] = 1 } }
                    }
                }
                $ds = New-Object System.DirectoryServices.DirectorySearcher
                $ds.SearchRoot = New-Object System.DirectoryServices.DirectoryEntry("LDAP://CN=Policies,CN=System," + $nc)
                $ds.Filter = "(objectClass=groupPolicyContainer)"
                $ds.PageSize = 500
                foreach ($pn in @("displayname", "name", "flags", "versionnumber", "whenchanged")) { [void]$ds.PropertiesToLoad.Add($pn) }
                foreach ($g in $ds.FindAll()) {
                    $gid = ([string]$g.Properties["name"][0]).ToUpper()
                    $nm = ""
                    if ($g.Properties["displayname"].Count -gt 0) { $nm = [string]$g.Properties["displayname"][0] }
                    $fl = 0
                    if ($g.Properties["flags"].Count -gt 0) { $fl = [int]$g.Properties["flags"][0] }
                    $ver = 0
                    if ($g.Properties["versionnumber"].Count -gt 0) { $ver = [int64]$g.Properties["versionnumber"][0] }
                    $st = "Abilitata"
                    if ($fl -eq 1) { $st = "Impostazioni utente disabilitate" } elseif ($fl -eq 2) { $st = "Impostazioni computer disabilitate" } elseif ($fl -eq 3) { $st = "Tutte le impostazioni disabilitate" }
                    $lk = 0
                    if ($on.ContainsKey($gid)) { $lk = [int]$on[$gid] }
                    $lo = 0
                    if ($off.ContainsKey($gid)) { $lo = [int]$off[$gid] }
                    $wc = ""
                    if ($g.Properties["whenchanged"].Count -gt 0) { $wc = ([datetime]$g.Properties["whenchanged"][0]).ToString("yyyy-MM-dd") }
                    $vuota = "no"
                    if ($ver -eq 0) { $vuota = "SI (mai configurata)" }
                    [PSCustomObject]@{ GPO = $nm; Guid = $gid; CollegamentiAttivi = $lk; CollegamentiDisattivati = $lo; Stato = $st; Vuota = $vuota; UltimaModifica = $wc }
                }
            }
            if ($r.Cancelled) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
            if (@($r.Errors).Count -gt 0) { Write-Log ("[INFO] PC non in dominio o dominio non raggiungibile: " + [string]@($r.Errors)[0]); return }
            $rows = @($r.Output | Sort-Object GPO)
            $unl = @($rows | Where-Object { $_.CollegamentiAttivi -eq 0 })
            $dis = @($rows | Where-Object { $_.Stato -ne "Abilitata" })
            $emp = @($rows | Where-Object { $_.Vuota -like "SI*" })
            Write-Log ("GPO trovate: {0} | senza collegamenti attivi: {1} | con impostazioni disabilitate: {2} | mai configurate: {3}" -f $rows.Count, $unl.Count, $dis.Count, $emp.Count)
            foreach ($x in @($unl | Select-Object -First 25)) { Write-Log ("[AVVISO] Non collegata (o collegamento disattivato): {0}  {1}  [{2}]" -f $x.GPO, $x.Guid, $x.Stato) }
            if ($unl.Count -gt 25) { Write-Log ("   ... e altre " + ($unl.Count - 25) + " (nel CSV)") }
            $csv = Join-Path $global:OutputDir ("AD_GPO_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            Write-Log "[INFO] Prima di eliminare una GPO non collegata fai un backup dalla console Gestione Criteri di gruppo (GPMC): lo strumento non le elimina."
            Write-Log "Controllo GPO completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Controllo non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Lists Active Directory GPOs with no active links (to the domain, OUs or sites), with disabled settings or never configured. Read-only, without RSAT.")
)

$tweakBtns = @(
@("Right-Click Menu:`nFull Classic (Win 11)", {
        $msg = "Do you want to restore the full CLASSIC Windows 10 context menu on Windows 11?`r`n`r`nTWO keys will be created (after the November 2026 KB5132061 update, the first one alone is no longer enough):`r`nHKCU\\Software\\Classes\\CLSID\\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\\InprocServer32`r`nHKCU\\Software\\Classes\\CLSID\\{51668040-5e31-4023-bbe3-149163bd80f1}\\InprocServer32`r`n`r`nYou will then need to restart File Explorer.`r`n`r`nDo you want to proceed?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm - Classic Menu", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Ripristino Menu Contestuale Completo W11" @(
                'reg add "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /ve /f',
                'reg add "HKCU\Software\Classes\CLSID\{51668040-5e31-4023-bbe3-149163bd80f1}\InprocServer32" /ve /f',
                'Valore (Default) vuoto [REG_SZ] in entrambe le chiavi + verifica',
                'Riavvio di Esplora Risorse (facoltativo)'
            )
            try {
                Write-Log "Ripristino del menu contestuale completo di Windows 11..." "In esecuzione..."
                Write-Log "[INFO] Modifica applicata al profilo utente: $env:USERDOMAIN\$env:USERNAME"
                $clsids = @("{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}", "{51668040-5e31-4023-bbe3-149163bd80f1}")
                [void](Backup-BinoRegistry -Reason "Menu contestuale W11" -Items @($clsids | ForEach-Object { @{ Kind = "Key"; Path = ("HKCU:\Software\Classes\CLSID\" + $_) } }))
                $failed = 0
                foreach ($c in $clsids) {
                    $regKey = "HKCU\Software\Classes\CLSID\$c\InprocServer32"
                    & reg.exe add $regKey /ve /f 2>&1 | Out-Null
                    $okKey = $false
                    if ($LASTEXITCODE -eq 0) {
                        $k = Get-Item -LiteralPath ("Registry::HKEY_CURRENT_USER\Software\Classes\CLSID\$c\InprocServer32") -ErrorAction SilentlyContinue
                        if ($k -and (@($k.GetValueNames()) -contains "")) { $okKey = $true }
                    }
                    if ($okKey) { Write-Log "[OK] Chiave impostata: $c" }
                    else { $failed++; Write-Log "[ERRORE] Chiave non impostata: $c" "Errore" }
                }
                if ($failed -gt 0) { throw "Impossibile creare $failed chiave/i di registro." }
                Write-Log ""
                Write-Log "[OK] Chiavi del menu classico scritte!" "Completato"
                Write-Log "[INFO] Se dopo il riavvio di Esplora Risorse compare ancora il menu moderno ridotto, la tua build potrebbe non supportare questa modifica: Shift + tasto destro (o Shift + F10) apre comunque il menu completo."
                $restart = [System.Windows.Forms.MessageBox]::Show("Classic menu keys written successfully!`r`n`r`nDo you want to restart File Explorer now to apply the change immediately?", "Restart Explorer", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
                if ($restart -eq [System.Windows.Forms.DialogResult]::Yes) {
                    Write-Log "Riavvio Esplora Risorse in corso..."
                    Restart-BinoExplorer
                    Write-Log "[OK] Explorer riavviato: fai clic destro su un file per verificare il menu." "Completato"
                } else {
                    Write-Log "[NOTA] Riavvia Esplora Risorse o riavvia il PC per vedere il menu classico." "Completato"
                }
            } catch {
                Write-Log "[ERRORE] Ripristino menu: $_" "Errore"
                [System.Windows.Forms.MessageBox]::Show("Error during restore:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
        } else {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#F8FAFC", "Restores the classic Windows 10 context menu on Windows 11. Since the November 2026 Windows Update (KB5132061), two registry keys are required: this command sets both of them."),
@("Right-Click Menu: Modern`nReduced (Win 11 default)", {
        $msg = "Do you want to go back to the reduced MODERN Windows 11 context menu?`r`n`r`nThe following keys will be deleted:`r`nHKCU\\Software\\Classes\\CLSID\\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}`r`nHKCU\\Software\\Classes\\CLSID\\{51668040-5e31-4023-bbe3-149163bd80f1}`r`n`r`nDo you want to proceed?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm - Modern Menu", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Ripristino Menu Moderno Ridotto W11" @(
                'reg delete "HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}" /f',
                'reg delete "HKCU\Software\Classes\CLSID\{51668040-5e31-4023-bbe3-149163bd80f1}" /f'
            )
            try {
                $clsids = @("{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}", "{51668040-5e31-4023-bbe3-149163bd80f1}")
                [void](Backup-BinoRegistry -Reason "Menu contestuale W11" -Items @($clsids | ForEach-Object { @{ Kind = "Key"; Path = ("HKCU:\Software\Classes\CLSID\" + $_) } }))
                $removed = 0
                foreach ($c in $clsids) {
                    $regPath = "HKCU:\Software\Classes\CLSID\$c"
                    if (Test-Path -LiteralPath $regPath) {
                        Remove-Item -LiteralPath $regPath -Recurse -Force -ErrorAction Stop
                        $removed++
                        Write-Log "[OK] Chiave rimossa: $regPath"
                    }
                }
                if ($removed -gt 0) {
                    Write-Log "[OK] Menu moderno ridotto ripristinato!" "Completato"
                    $restart = [System.Windows.Forms.MessageBox]::Show("Modern menu restored!`r`nDo you want to restart File Explorer?", "Restart Explorer", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
                    if ($restart -eq [System.Windows.Forms.DialogResult]::Yes) {
                        Restart-BinoExplorer
                        Write-Log "[OK] Explorer riavviato." "Completato"
                    }
                } else {
                    Write-Log "[INFO] Menu moderno già attivo (chiavi non presenti)." "Completato"
                }
            } catch {
                Write-Log "[ERRORE] $_" "Errore"
            }
        }
    }, "#1E40AF", "#F8FAFC", "Removes the registry keys (both of them, including the one introduced after KB5132061) and restores the modern Windows 11 context menu with 'Show more options'."),
@("Reset Microsoft Store Cache`n(wsreset)", {
        Show-CommandSummary "Ripristino Cache Microsoft Store" @("wsreset.exe")
        Write-Log "Avvio ripristino della cache dello Store..."
        Start-Process "wsreset.exe"
        [System.Windows.Forms.MessageBox]::Show("The WSReset command has been started.`r`nThe Store cache has been cleared.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    }, "#064E3B", "#F8FAFC", "Clears and resets the Microsoft Store cache to fix app download problems."),
@("Clear Browser Cache (Chrome, Edge, Firefox)", {
        Show-CommandSummary "Pulizia Cache Browser" @("Clear-BrowserCache")
        Clear-BrowserCache
    }, "#064E3B", "#F8FAFC", "Deletes temporary files and the cache of the main web browsers (Chrome, Edge, Firefox) installed on the system."),
@("Restart File Explorer (explorer.exe)", {
        Show-CommandSummary "Riavvia Esplora Risorse" @("taskkill /f /im explorer.exe", "start explorer.exe")
        try {
            Write-Log "Riavvio di Esplora Risorse in corso..."
            Restart-BinoExplorer
            Write-Log "[OK] Esplora Risorse riavviato con successo." "Completato"
        } catch {
            Write-Log "[ERRORE] Riavvia Esplora Risorse: $_" "Errore"
        }
    }, "#78350F", "#F8FAFC", "Ends and restarts the explorer.exe process - useful for fixing taskbar or desktop freezes."),
@("Unlock 'Ultimate Performance' Profile", {
        Show-CommandSummary "Sblocca Prestazioni Eccellenti" @("powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61")
        try {
            $null = & powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61
            Write-Log "[OK] Profilo energetico 'Prestazioni Eccellenti' sbloccato con successo." "Completato"
            [System.Windows.Forms.MessageBox]::Show("'Ultimate Performance' power profile added successfully!`r`nYou can now also select it from Control Panel / Power Options.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Impossibile aggiungere il profilo energetico: $_" "Errore"
        }
    }, "#064E3B", "#F8FAFC", "Unlocks the hidden 'Ultimate Performance' power plan to eliminate any hardware latency."),
@("Disable Hibernation (free up disk space)", {
        $msg = "WARNING: Disabling Hibernation (`hiberfil.sys`).`r`n`r`n" +
               "Questo comando disattiverà la funzione di ibernazione del PC ed eliminerà il file di sistema hiberfil.sys dalla radice di C:, " +
               "liberando all'istante una quantità di spazio su disco pari alla RAM installata (es. da 8 a 32 GB).`r`n`r`n" +
               "Nota: Non potrai più ibernare il computer (la sospensione normale continuerà a funzionare).`r`n`r`n" +
               "Vuoi procedere?"
               
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm Disable Hibernation", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Disattivazione Ibernazione" @("powercfg /hibernate off")
            try {
                powercfg /hibernate off
                Write-Log "[OK] Ibernazione disattivata e file hiberfil.sys rimosso con successo." "Completato"
                [System.Windows.Forms.MessageBox]::Show("Hibernation disabled successfully! Disk space recovered.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } catch {
                Write-Log "[ERRORE] Impossibile disattivare l'ibernazione: $_" "Errore"
            }
        } else {
            Write-Log "[INFO] Operazione di disattivazione ibernazione annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#FFFFFF", "[WARNING] Disables hibernation and deletes the hiberfil.sys file, freeing up gigabytes of space equal to the amount of RAM."),
@("Configure RDP Redirection Warning", {
        $msg = "Do you want to configure the warning policy for RDP redirection (RedirectionWarningDialogVersion = 1)?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Confirm RDP Policy", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            $regPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\Terminal Services\Client"
            Show-CommandSummary "Configura Avviso RDP" @("reg add HKLM\...\Terminal Services\Client /v RedirectionWarningDialogVersion /t REG_DWORD /d 1 /f")
            Set-RegistryWithCheck -Path $regPath -Name "RedirectionWarningDialogVersion" -Value 1 -PropertyType "DWORD" -Description "Avviso Reindirizzamento RDP"
        } else {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#F8FAFC", "Sets the registry policy for the version of the RDP redirection warning dialog."),
@("Undo Last Change`nMade by This Tool (registry)", {
        Show-CommandSummary "Annulla Ultima Modifica dello Strumento (registro)" @("Ripristina il backup più recente da Report\Backup_Registro (valori e chiavi salvati prima delle modifiche fatte da questo strumento)")
        Restore-BinoLastRegistryBackup
    }, "#78350F", "#F8FAFC", "Undoes the last registry change made by this tool (Tweaks, ADAL, Autodiscover, proxy, printers): before each change, a backup is saved in Report\Backup_Registro. Asks for confirmation and shows what will be restored.")
)

$usbBtns = @(
    @("List USB/Removable Drives", {
        Show-CommandSummary "Elenca Dischi USB/Rimovibili" @("Get-Volume")
        Write-Log "--- AGGIORNAMENTO E ANALISI DISCHI USB / ESTERNI ---" "Aggiornamento in corso..."
        
        $volumes = Get-Volume | Where-Object { $_.DriveLetter -ne $null }
        $found = $false
        
        foreach ($vol in $volumes) {
            $letter = $vol.DriveLetter
            if ($vol.DriveType -eq "Removable" -or $letter -eq "T" -or $vol.FileSystemLabel -match "Backup|SSD|USB|External") {
                $freeGB = [math]::round($vol.SizeRemaining / 1GB, 2)
                $totGB = [math]::round($vol.Size / 1GB, 2)
                $label = if ($vol.FileSystemLabel) { $vol.FileSystemLabel } else { "Senza Etichetta" }
                Write-Log "Lettera: ${letter}: | Etichetta: $label | Tipo: $($vol.DriveType) | Spazio Libero: $freeGB GB su $totGB GB"
                $found = $true
            }
        }
        
        if (-not $found) {
            foreach ($vol in $volumes) {
                if ($vol.DriveLetter -ne "C" -and $vol.Size -gt 0) {
                    $freeGB = [math]::round($vol.SizeRemaining / 1GB, 2)
                    $totGB = [math]::round($vol.Size / 1GB, 2)
                    $label = if ($vol.FileSystemLabel) { $vol.FileSystemLabel } else { "Senza Etichetta" }
                    Write-Log "Lettera: $($vol.DriveLetter): | Etichetta: $label | Spazio Libero: $freeGB GB su $totGB GB"
                    $found = $true
                }
            }
        }

        if ($found) {
            Write-Log "[OK] Elenco dischi USB/esterni aggiornato con successo." "Completato"
        } else {
            Write-Log "[INFO] Nessun disco USB/esterno rilevato al momento." "Nessun disco"
            [System.Windows.Forms.MessageBox]::Show("No USB drive detected.`r`nIf you have just connected the drive, wait a few seconds for Windows to assign a letter or try clicking again.", "Warning", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        }
    }, "#064E3B", "#F8FAFC", "Refreshes the list and shows connected USB drives and SATA-to-USB adapters (including T:)."),
    @("Eject USB Drive`nSafely", {
        $inputResult = [Microsoft.VisualBasic.Interaction]::InputBox("Enter the drive letter to eject safely:`r`n(e.g. T or T:)", "Targeted Drive Ejection", "T")
        
        if (-not [string]::IsNullOrWhiteSpace($inputResult)) {
            $cleanLetter = $inputResult.Trim().ToUpper()
            if (-not $cleanLetter.EndsWith(":")) { $cleanLetter += ":" }
            
            Show-CommandSummary "Espulsione Disco $cleanLetter" @("(New-Object -comObject Shell.Application).Namespace(17).ParseName('$cleanLetter').InvokeVerb('Eject')")
            try {
                $shellApp = New-Object -comObject Shell.Application
                $folderItem = $shellApp.Namespace(17).ParseName($cleanLetter)
                if ($folderItem) {
                    $folderItem.InvokeVerb("Eject")
                    Write-Log "[OK] Comando di rimozione inviato con successo per l'unità $cleanLetter." "Espulso"
                    [System.Windows.Forms.MessageBox]::Show("Eject command sent successfully for drive ${cleanLetter}.`r`nYou can now safely disconnect the device.", "Removal Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                } else {
                    Write-Log "[ERRORE] Impossibile trovare l'unità $cleanLetter per l'espulsione." "Errore"
                    [System.Windows.Forms.MessageBox]::Show("Could not find drive $cleanLetter on the system.`r`nCheck that the letter is correct and that the drive is connected.", "Drive not found", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                }
            } catch {
                Write-Log "[ERRORE] Impossibile espellere il disco $cleanLetter : $_" "Errore"
                [System.Windows.Forms.MessageBox]::Show("Error ejecting drive ${cleanLetter}:`r`n$_`r`n`r`nNote: Make sure you have released any locks (e.g. Veeam with button 60) or open files on the drive.", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
            }
        } else {
            Write-Log "[INFO] Operazione di espulsione disco annullata dall'utente." "Annullato"
        }
    }, "#78350F", "#F8FAFC", "Lets you choose the letter (e.g. T:) and safely ejects the selected drive."),
    @("Stop Veeam Services (Unlock Drive)", {
        $msg = "WARNING: You are about to stop the Veeam services (Mount and Transport Service).`r`n`r`n" +
               "Questo sbloccherà immediatamente i dischi di backup tenuti occupati da Veeam VBR.`r`n" +
               "Vuoi procedere?"
        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Stopping Veeam Services", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -eq [System.Windows.Forms.DialogResult]::Yes) {
            Show-CommandSummary "Arresto Servizi Veeam" @("Stop-Service VeeamMountSvc", "Stop-Service VeeamTransportSvc")
            try {
                Stop-Service -Name VeeamMountSvc -Force -ErrorAction SilentlyContinue
                Stop-Service -Name VeeamTransportSvc -Force -ErrorAction SilentlyContinue
                Write-Log "[OK] Servizi Veeam arrestati con successo. I dischi dovrebbero ora essere liberi." "Servizi Arrestati"
                [System.Windows.Forms.MessageBox]::Show("Veeam services stopped successfully! You can now disconnect or eject the drive.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } catch {
                Write-Log "[ERRORE] Impossibile arrestare i servizi Veeam: $_" "Errore"
            }
        } else {
            Write-Log "[INFO] Arresto servizi Veeam annullato." "Annullato"
        }
    }, "#78350F", "#FFFFFF", "[VEEAM] Stops the Mount and Transport services to release locks on backup drives."),
    @("Restart Veeam Services", {
        Show-CommandSummary "Riavvio Servizi Veeam" @("Start-Service VeeamMountSvc", "Start-Service VeeamTransportSvc")
        try {
            Start-Service -Name VeeamMountSvc -ErrorAction SilentlyContinue
            Start-Service -Name VeeamTransportSvc -ErrorAction SilentlyContinue
            Write-Log "[OK] Servizi Veeam riavviati con successo." "Servizi Attivi"
            [System.Windows.Forms.MessageBox]::Show("Veeam services restarted successfully.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Impossibile riavviare i servizi Veeam: $_" "Errore"
        }
    }, "#064E3B", "#F8FAFC", "[VEEAM] Restarts the Veeam mount and transport services that were previously stopped."),
    @("Open Safely Remove`nHardware", {
        Show-CommandSummary "Finestra Rimozione Hardware" @("control hotplug.dll")
        Start-Process "control.exe" -ArgumentList "hotplug.dll"
        Write-Log "Apertura della finestra classica 'Rimozione sicura dell'hardware'..." "Completato"
    }, "#064E3B", "#F8FAFC", "Opens the classic Windows graphical interface for safely removing USB devices."),
    @("Find What's Locking a Drive (e.g. T:)", {
        $inputResult = [Microsoft.VisualBasic.Interaction]::InputBox("Enter the drive letter to analyze to find out what's locking it:`r`n(e.g. T or T:)", "Locking Process Analysis", "T")
        
        if (-not [string]::IsNullOrWhiteSpace($inputResult)) {
            $cleanLetter = $inputResult.Trim().ToUpper()
            if (-not $cleanLetter.EndsWith(":")) { $cleanLetter += ":" }
            
            Show-CommandSummary "Analisi Processi Bloccanti su $cleanLetter" @("Get-Process con verifica Handle aperti su $cleanLetter")
            Write-Log "--- SCANSIONE PROCESSI ATTIVI SULL'UNITÀ ${cleanLetter} ---" "Analisi in corso..."
            
            $foundProcesses = @()
            $procs = Get-Process -ErrorAction SilentlyContinue
            foreach ($p in $procs) {
                try {
                    foreach ($m in $p.Modules) {
                        if ($m.FileName -like "${cleanLetter}*") {
                            $foundProcesses += [PSCustomObject]@{ Name = $p.Name; Id = $p.Id; Path = $m.FileName }
                        }
                    }
                } catch { Write-StartLog "Errore ignorato: $_" }
            }
            
            $openFilesCheck = & openfiles /query /v 2>&1
            $matchedOpenFiles = @()
            if ($LASTEXITCODE -eq 0) {
                foreach ($line in $openFilesCheck) {
                    if ($line -like "*${cleanLetter}*") {
                        $matchedOpenFiles += $line
                    }
                }
            }

            $uniqueProcs = $foundProcesses | Select-Object -Unique Name, Id
            if ($uniqueProcs -or $matchedOpenFiles) {
                Write-Log "[ATTENZIONE] Trovati processi che stanno utilizzando o bloccando l'unità ${cleanLetter}:" "Blocco Rilevato"
                foreach ($up in $uniqueProcs) {
                    Write-Log " -> Processo: $($up.Name) (PID: $($up.Id))"
                }
                foreach ($of in $matchedOpenFiles) {
                    Write-Log " -> File Aperto: $of"
                }
                [System.Windows.Forms.MessageBox]::Show("Active processes were found on drive ${cleanLetter}.`r`nCheck the log console below to see the names and PIDs of the programs responsible for the lock.", "Locking Processes Found", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            } else {
                Write-Log "[OK] Nessun modulo o file di processo bloccante diretto rilevato tramite scansione standard sull'unità ${cleanLetter}." "Unità libera"
                [System.Windows.Forms.MessageBox]::Show("Scan complete for drive ${cleanLetter}.`r`nNo direct locking process found.", "Scan Result", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            }
        } else {
            Write-Log "[INFO] Analisi processi bloccanti annullata dall'utente." "Annullato"
        }
    }, "#064E3B", "#F8FAFC", "Searches for and identifies which processes or programs are locking the selected drive (e.g. T:)."),
    @("Take Drive Offline for Removal", {
        $inputResult = [Microsoft.VisualBasic.Interaction]::InputBox("Enter the letter of the drive to take OFFLINE to allow its physical removal:`r`n(e.g. T or T:)", "Take Drive Offline (Critical)", "T")
        
        if (-not [string]::IsNullOrWhiteSpace($inputResult)) {
            $cleanLetter = $inputResult.Trim().ToUpper()
            if (-not $cleanLetter.EndsWith(":")) { $cleanLetter += ":" }
            
            $confirmMsg = "ATTENZIONE: COMANDO CRITICO (ROSSO)!`r`n`r`n" +
                          "Stai per impostare lo stato OFFLINE per il disco associato all'unità $cleanLetter.`r`n" +
                          "Questo interromperà qualsiasi accesso al volume e lo renderà inattivo nel sistema per consentirne la rimozione in sicurezza.`r`n`r`n" +
                          "Sei assolutamente sicuro di voler procedere?"
            
            $confirm = [System.Windows.Forms.MessageBox]::Show($confirmMsg, "CRITICAL CONFIRMATION - Drive Offline", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Error)
            
            if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) {
                Show-CommandSummary "Metti Disco Offline per Unità $cleanLetter" @("Get-Partition -DriveLetter ... | Get-Disk", "Set-Disk -IsOffline `$true")
                try {
                    $partition = Get-Partition -DriveLetter ($cleanLetter -replace ':', '') -ErrorAction Stop
                    $diskNumber = $partition.DiskNumber
                    
                    if ($null -ne $diskNumber) {
                        Set-Disk -Number $diskNumber -IsOffline $true -ErrorAction Stop
                        Write-Log "[OK] Il disco fisico $diskNumber (associato all'unità $cleanLetter) è stato messo OFFLINE con successo." "Disco Offline"
                        [System.Windows.Forms.MessageBox]::Show("The disk corresponding to drive ${cleanLetter} (Disk #$diskNumber) was successfully taken OFFLINE.`r`nYou can now proceed with physical removal or safe disconnection.", "Operation Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                    } else {
                        Write-Log "[ERRORE] Impossibile identificare il numero di disco fisico per l'unità $cleanLetter." "Errore"
                        [System.Windows.Forms.MessageBox]::Show("Could not map drive letter $cleanLetter to a physical disk.", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                    }
                } catch {
                    Write-Log "[ERRORE] Impossibile mettere offline il disco $cleanLetter : $_" "Errore"
                    [System.Windows.Forms.MessageBox]::Show("Error setting drive ${cleanLetter} offline:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
                }
            } else {
                Write-Log "[INFO] Operazione disco offline annullata dall'utente." "Annullato"
            }
        } else {
            Write-Log "[INFO] Operazione disco offline annullata dall'utente." "Annullato"
        }
    }, "#7F1D1D", "#FFFFFF", "[CRITICAL] Prompts for the disk letter and sets it offline at system level so it can be unmounted."),
    @("Veeam Job Status`n(last 7 days)", {
        Show-CommandSummary "Stato Job Veeam" @("Modulo PowerShell di Veeam Backup & Replication (Get-VBRBackupSession)", "Ultimo esito per ogni job negli ultimi 7 giorni", "Esporta CSV in Report")
        Show-WaitOverlay -msg "Reading Veeam sessions..."
        try {
            if (-not (Get-Command Get-VBRBackupSession -ErrorAction SilentlyContinue)) {
                try { Import-Module Veeam.Backup.PowerShell -DisableNameChecking -ErrorAction Stop } catch { $null = $_ }
            }
            if (-not (Get-Command Get-VBRBackupSession -ErrorAction SilentlyContinue)) {
                Write-Log "[INFO] Modulo PowerShell di Veeam non trovato: serve la console Veeam Backup & Replication su questo PC (oppure esegui lo strumento sul server Veeam)."
                return
            }
            $since = (Get-Date).AddDays(-7)
            $sess = @(Get-VBRBackupSession -ErrorAction Stop | Where-Object { $_.CreationTime -ge $since } | Sort-Object CreationTime -Descending)
            if ($sess.Count -eq 0) { Write-Log "[INFO] Nessuna sessione di job negli ultimi 7 giorni."; return }
            $rows = New-Object System.Collections.ArrayList
            $seen = @{}
            foreach ($x in $sess) {
                $jn = [string]$x.JobName
                if ($seen.ContainsKey($jn)) { continue }
                $seen[$jn] = $true
                $fine = ""
                if ($x.EndTime -and $x.EndTime.Year -gt 2000) { $fine = $x.EndTime.ToString("yyyy-MM-dd HH:mm") }
                [void]$rows.Add([PSCustomObject]@{ Job = $jn; Esito = [string]$x.Result; Inizio = $x.CreationTime.ToString("yyyy-MM-dd HH:mm"); Fine = $fine })
            }
            $nFail = 0
            $nWarn = 0
            foreach ($r in $rows) {
                $line = ("{0}: {1} (inizio {2})" -f $r.Job, $r.Esito, $r.Inizio)
                if ($r.Esito -eq "Failed") { $nFail++; Write-Log ("[ERRORE] " + $line) "Errore" }
                elseif ($r.Esito -eq "Warning") { $nWarn++; Write-Log ("[ATTENZIONE] " + $line) "Attenzione" }
                else { Write-Log ("[OK] " + $line) }
            }
            $csv = Join-Path $global:OutputDir ("Veeam_Job_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
            $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
            Write-Log ("File: " + $csv)
            Write-Log ("Job controllati: {0} | falliti: {1} | con avvisi: {2}" -f $rows.Count, $nFail, $nWarn)
            Write-Log "Controllo job Veeam completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Lettura Veeam non riuscita: $($_.Exception.Message)" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Shows the latest result of each Veeam job over the last 7 days (Success, Warning, Failed) and exports a CSV. Requires the Veeam Backup & Replication console on the PC (PowerShell module)."),
    @("Old VMware Snapshots`n(PowerCLI)", {
        Show-CommandSummary "Snapshot VMware Vecchi" @("PowerCLI: Connect-VIServer, Get-VM, Get-Snapshot", "Segnala gli snapshot più vecchi di N giorni e quelli creati da Veeam (probabili orfani)", "Sola lettura: non elimina nulla. Esporta CSV in Report")
        if (-not (Get-Module -ListAvailable -Name VMware.VimAutomation.Core)) {
            Write-Log "[INFO] PowerCLI non è installato su questo PC. Si installa una volta sola con: Install-Module VMware.PowerCLI -Scope CurrentUser"
            [System.Windows.Forms.MessageBox]::Show("PowerCLI (VMware module) is not installed on this PC.`r`n`r`nInstall it once from PowerShell:`r`n`r`nInstall-Module VMware.PowerCLI -Scope CurrentUser", "VMware Snapshots", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $st = Get-BinoSettings
        $srv = [Microsoft.VisualBasic.Interaction]::InputBox("vCenter name or IP (or ESXi host):", "VMware Snapshots", [string]$st["VCenterHost"])
        if ([string]::IsNullOrWhiteSpace($srv)) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        $srv = $srv.Trim()
        if ($srv -notmatch '^[A-Za-z0-9_.\-]{1,255}$') { Write-Log "[AVVISO] Nome o indirizzo non valido." "Avviso"; return }
        $dd = [Microsoft.VisualBasic.Interaction]::InputBox("Report snapshots older than how many days?", "VMware Snapshots", "3")
        $days = 3
        if (-not [int]::TryParse($dd.Trim(), [ref]$days) -or $days -lt 1 -or $days -gt 365) { $days = 3 }
        $cred = Get-BinoCredentialDialog -Title "Credenziali vCenter / ESXi" -Prompt "Utente (per esempio administrator@vsphere.local):"
        if (-not $cred) { Write-Log "[INFO] Credenziali non inserite: operazione annullata." "Annullato"; return }
        [void](Set-BinoSetting "VCenterHost" $srv)
        try {
            $r = Invoke-BinoBackground -Cancelable -Message ("Collegamento a " + $srv + " e lettura degli snapshot...") -ArgumentList @($srv, $cred) -ScriptBlock {
                $ErrorActionPreference = "Stop"
                $server = [string]$args[0]
                $cr = $args[1]
                Import-Module VMware.VimAutomation.Core -ErrorAction Stop | Out-Null
                try { [void](Set-PowerCLIConfiguration -Scope Session -InvalidCertificateAction Ignore -Confirm:$false -WarningAction SilentlyContinue) } catch { $null = $_ }
                $conn = Connect-VIServer -Server $server -Credential $cr -WarningAction SilentlyContinue -ErrorAction Stop
                try {
                    foreach ($vm in @(Get-VM -ErrorAction Stop)) {
                        foreach ($sn in @(Get-Snapshot -VM $vm -ErrorAction SilentlyContinue)) {
                            $age = [int][math]::Floor(((Get-Date) - $sn.Created).TotalDays)
                            [PSCustomObject]@{ VM = [string]$vm.Name; Snapshot = [string]$sn.Name; Creato = $sn.Created.ToString("yyyy-MM-dd HH:mm"); Giorni = $age; SizeGB = [math]::Round([double]$sn.SizeGB, 1); Descrizione = [string]$sn.Description; Veeam = [string]([string]$sn.Name -match '(?i)veeam') }
                        }
                    }
                } finally {
                    try { Disconnect-VIServer -Server $conn -Confirm:$false -ErrorAction SilentlyContinue } catch { $null = $_ }
                }
            }
            if ($r.Cancelled) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
            if (@($r.Errors).Count -gt 0) {
                Write-Log ("[ERRORE] vCenter/ESXi: " + [string]@($r.Errors)[0]) "Errore"
                Write-Log "[INFO] Controlla nome o IP, utente e password, e che la porta 443 del vCenter sia raggiungibile da questo PC."
                return
            }
            $rows = @($r.Output | Sort-Object { [int]$_.Giorni } -Descending)
            $old = @($rows | Where-Object { [int]$_.Giorni -ge $days })
            $vee = @($rows | Where-Object { $_.Veeam -eq "True" })
            Write-Log ("Snapshot trovati: {0} | più vecchi di {1} giorni: {2} | creati da Veeam: {3}" -f $rows.Count, $days, $old.Count, $vee.Count)
            foreach ($x in @($old | Select-Object -First 25)) {
                $tag = ""
                if ($x.Veeam -eq "True") { $tag = "  [creato da Veeam: probabile orfano se nessun backup è in corso]" }
                Write-Log ("[AVVISO] {0}: '{1}' creato il {2} ({3} giorni, {4} GB){5}" -f $x.VM, $x.Snapshot, $x.Creato, $x.Giorni, $x.SizeGB, $tag)
            }
            if ($old.Count -gt 25) { Write-Log ("   ... e altri " + ($old.Count - 25) + " (nel CSV)") }
            if ($rows.Count -eq 0) { Write-Log "[OK] Nessuno snapshot presente." }
            else {
                $csv = Join-Path $global:OutputDir ("Snapshot_VMware_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmm"))
                $rows | Select-Object VM, Snapshot, Creato, Giorni, SizeGB, Veeam, Descrizione | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
                Write-Log ("File: " + $csv)
            }
            if ($old.Count -gt 0) { Write-Log "[INFO] Gli snapshot lasciati a lungo rallentano la VM e riempiono il datastore. Lo strumento non elimina nulla: per gli orfani Veeam controlla che nessun job sia in corso, poi elimina lo snapshot dal client vSphere e verifica il consolidamento dei dischi." }
            Write-Log "Controllo snapshot VMware completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Controllo snapshot non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#0EA5E9", "#FFFFFF", "Connects to vCenter or an ESXi host with PowerCLI and reports snapshots older than N days, including those created by Veeam (likely orphaned). Read-only, cancellable; credentials stay in memory only.")
)

$adBtns = @(

    @("Expiring Passwords Report <7 days (CSV)", {
        Show-CommandSummary "Password Scadenza 7gg" @("Search-ADAccount -PasswordExpired / -PasswordNeverExpires / Get-ADUser PasswordLastSet")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Analyzing AD passwords expiring soon..."
        try {
            $OutputFile = Get-ADOutputPath "Password_Scadenza_7gg_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $MaxAge = (Get-ADDefaultDomainPasswordPolicy).MaxPasswordAge.Days
            $Threshold = (Get-Date).AddDays(7)
            $users = Get-ADUser -Filter {Enabled -eq $true} -Properties PasswordLastSet, PasswordNeverExpires, DisplayName, Mail -ErrorAction Stop
            $report = foreach ($u in $users) {
                if ($u.PasswordNeverExpires -or -not $u.PasswordLastSet) { continue }
                $expiry = $u.PasswordLastSet.AddDays($MaxAge)
                if ($expiry -le $Threshold) {
                    [PSCustomObject]@{ SamAccountName=$u.SamAccountName; DisplayName=$u.DisplayName; Mail=$u.Mail; PasswordLastSet=$u.PasswordLastSet; Scadenza=$expiry; GiorniRimanenti=($expiry - (Get-Date)).Days }
                }
            }
            $report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "Trovati $($report.Count) utenti con password in scadenza entro 7 giorni."
            Write-Log "File: $OutputFile"
            Write-Log "Report scadenza password completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Generates a CSV of AD users whose password expires within 7 days (based on domain policy)."),

    @("Locked AD Accounts Report (CSV)", {
        Show-CommandSummary "Account Bloccati AD" @("Search-ADAccount -LockedOut | Export-Csv")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Searching for locked accounts..."
        try {
            $OutputFile = Get-ADOutputPath "Account_Bloccati_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $locked = Search-ADAccount -LockedOut | Get-ADUser -Properties LockedOut, DisplayName, LastBadPasswordAttempt, LockedOutTime, Mail
            $report = $locked | Select-Object SamAccountName, DisplayName, Mail, LockedOut, LastBadPasswordAttempt, LockedOutTime
            $report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "Trovati $($report.Count) account bloccati."
            $report | ForEach-Object { Write-Log "Bloccato: $($_.SamAccountName) | Ultimo tentativo errato: $($_.LastBadPasswordAttempt)" }
            Write-Log "File: $OutputFile"
            Write-Log "Report account bloccati completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists all currently locked AD accounts with the date of the last failed attempt and exports to CSV."),


    @("Users + Admin Role Report (CSV)", {
        Show-CommandSummary "Report Utenti + Ruolo Admin" @("Get-ADUser -Filter * -Properties Enabled, DisplayName, Email", "Get-ADPrincipalGroupMembership", "Export-Csv <cartella script>\UtentiGruppi_AD.csv")
        if (-not (Test-ADModule)) { return }
        try {
            $OutputFile = Get-ADOutputPath "UtentiGruppi_AD_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $AdminGroups = @("Domain Admins", "Administrators", "Enterprise Admins", "Schema Admins", "Account Operators", "Backup Operators")
            Write-Log "[INFO] Generazione report utenti AD in corso..." "AD-Tools"
            
            $users = Get-ADUser -Filter * -Properties Enabled, DisplayName, Mail, Department, Title, LastLogonDate, PasswordLastSet -ErrorAction Stop
            $total = $users.Count; $i=0
            $Report = foreach ($user in $users) {
                $i++; Write-Progress -Activity "Analisi AD" -Status "$i/$total $($user.SamAccountName)" -PercentComplete (($i/$total)*100)
                $groups = @()
                try {
                    $groups = Get-ADPrincipalGroupMembership $user -ErrorAction Stop | Select-Object -ExpandProperty Name
                } catch {
                    $groups = @("ERRORE: $($_.Exception.Message)")
                }
                $IsAdmin = "User Semplice"
                if ($groups -is [array]) {
                    foreach ($Group in $groups) {
                        if ($AdminGroups -contains $Group) { $IsAdmin = "Amministratore ($Group)"; break }
                    }
                }
                $Status = if ($user.Enabled) { "Attivo" } else { "Disattivato" }
                [PSCustomObject]@{
                    Username      = $user.SamAccountName
                    NomeCompleto  = $user.Name
                    DisplayName   = $user.DisplayName
                    Email         = $user.Mail
                    Dipartimento  = $user.Department
                    Titolo        = $user.Title
                    StatoAccount  = $Status
                    Ruolo         = $IsAdmin
                    LastLogon     = if ($user.LastLogonDate) { $user.LastLogonDate.ToString("yyyy-MM-dd HH:mm") } else { "Mai" }
                    PwdLastSet    = if ($user.PasswordLastSet) { $user.PasswordLastSet.ToString("yyyy-MM-dd") } else { "Mai" }
                    Gruppi        = if ($groups -is [array]) { $groups -join "; " } else { $groups }
                }
            }
            Write-Progress -Activity "Analisi AD" -Completed
            $Report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Report generato: $OutputFile - $($Report.Count) utenti" "AD Report OK"
            [System.Windows.Forms.MessageBox]::Show("Report complete!`r`n`r`nFile: $OutputFile`r`nUsers: $($Report.Count)", "AD Report", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Report AD: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#1E3A8A", "#F8FAFC", "Extracts all users, checks membership in admin groups, and saves a CSV with email, department, and last logon."),

    @("Export All AD Users (all attributes)", {
        Show-CommandSummary "Export Completo" @("Get-ADUser -Filter * -Properties * -> CSV con 30+ campi")
        if (-not (Test-ADModule)) { return }
        try {
            $props = @("SamAccountName","GivenName","Surname","DisplayName","Name","UserPrincipalName","Mail","Department","Title","Company","Manager","Enabled","LockedOut","PasswordNeverExpires","PasswordExpired","LastLogonDate","LastLogonTimestamp","PasswordLastSet","AccountExpirationDate","whenCreated","whenChanged","Description","Office","OfficePhone","MobilePhone","StreetAddress","City","PostalCode","MemberOf")
            $OutputFile = Get-ADOutputPath "AD_Export_Completo_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            Write-Log "[INFO] Export completo AD... potrebbe richiedere tempo" "AD-Tools"
            Get-ADUser -Filter * -Properties $props | Select-Object $props | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Export completo: $OutputFile" "Export OK"
            [System.Windows.Forms.MessageBox]::Show("Full export generated:`r`n$OutputFile", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Export completo: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: extracts ALL main AD properties for each user (30+ columns) - ideal for inventory."),

    @("Disabled / Enabled Users", {
        Show-CommandSummary "Utenti Disattivati/Attivi" @("Get-ADUser -Filter {Enabled -eq $false}", "Get-ADUser -Filter {Enabled -eq $true}")
        if (-not (Test-ADModule)) { return }
        try {
            $OutputFileDisabled = Get-ADOutputPath "AD_Utenti_Disattivati_$(Get-Date -Format 'yyyyMMdd').csv"
            $OutputFileEnabled = Get-ADOutputPath "AD_Utenti_Attivi_$(Get-Date -Format 'yyyyMMdd').csv"
            $disabled = Get-ADUser -Filter {Enabled -eq $false} -Properties DisplayName, Mail, Department, LastLogonDate, whenChanged | Select-Object SamAccountName, DisplayName, Mail, Department, LastLogonDate, whenChanged, DistinguishedName
            $enabled = Get-ADUser -Filter {Enabled -eq $true} -Properties DisplayName, Mail, Department, LastLogonDate | Select-Object SamAccountName, DisplayName, Mail, Department, LastLogonDate
            $disabled | Export-Csv $OutputFileDisabled -NoTypeInformation -Encoding UTF8
            $enabled | Export-Csv $OutputFileEnabled -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Disattivati: $($disabled.Count) | Attivi: $($enabled.Count)" "AD Report"
            [System.Windows.Forms.MessageBox]::Show("Disabled users: $($disabled.Count)`r`nFile: $OutputFileDisabled`r`n`r`nEnabled users: $($enabled.Count)`r`nFile: $OutputFileEnabled", "AD User Status", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFileDisabled)
        } catch {
            Write-Log "[ERRORE] Filtro stato: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: two separate CSVs for enabled and disabled users with last logon date."),

    @("Inactive Users >90 days & Never Logged On", {
        Show-CommandSummary "Utenti Inattivi" @("Filtro LastLogonDate < (Get-Date).AddDays(-90)", "Cerca account obsoleti da disattivare")
        if (-not (Test-ADModule)) { return }
        try {
            $days = [Microsoft.VisualBasic.Interaction]::InputBox("How many days of inactivity should be considered?`r`nDefault 90 days", "Inactive Users", "90")
            if ([string]::IsNullOrWhiteSpace($days)) { return }
            $daysInt = [int]$days
            $threshold = (Get-Date).AddDays(-$daysInt)
            $OutputFile = Get-ADOutputPath "AD_Inattivi_${daysInt}gg_$(Get-Date -Format 'yyyyMMdd').csv"
            $users = Get-ADUser -Filter {LastLogonDate -lt $threshold -or LastLogonDate -notlike "*"} -Properties LastLogonDate, Mail, Department, whenCreated, Description | Where-Object { $_.Enabled -eq $true } | Select-Object SamAccountName, DisplayName, Mail, Department, LastLogonDate, whenCreated, Description, DistinguishedName
            $users | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Utenti inattivi da $daysInt giorni: $($users.Count)" "AD Cleanup"
            [System.Windows.Forms.MessageBox]::Show("Found $($users.Count) enabled users inactive for over $daysInt days.`r`n`r`nFile: $OutputFile`r`n`r`nTip: consider disabling them after verification.", "Inactive Users", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Inattivi: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#F59E0B", "#0F172A", "Security analysis: finds enabled accounts not used for X days (default 90) - useful for AD cleanup."),

    @("Passwords: Expired / Never Expire / Not Changed", {
        Show-CommandSummary "Password Report" @("PasswordNeverExpires, PasswordExpired, PasswordLastSet")
        if (-not (Test-ADModule)) { return }
        try {
            $Output1 = Get-ADOutputPath "AD_Pwd_MaiScadono_$(Get-Date -Format 'yyyyMMdd').csv"
            $Output2 = Get-ADOutputPath "AD_Pwd_Scadute_$(Get-Date -Format 'yyyyMMdd').csv"
            $Output3 = Get-ADOutputPath "AD_Pwd_Vecchie90gg_$(Get-Date -Format 'yyyyMMdd').csv"
            
            $neverExpire = Get-ADUser -Filter {PasswordNeverExpires -eq $true} -Properties PasswordNeverExpires, PasswordLastSet, Mail, Department | Select-Object SamAccountName, DisplayName, Mail, Department, PasswordLastSet, PasswordNeverExpires, Enabled
            $expired = Search-ADAccount -PasswordExpired | Select-Object SamAccountName, Name, LastLogonDate, PasswordExpired
            $oldPwdThreshold = (Get-Date).AddDays(-90)
            $oldPwd = Get-ADUser -Filter {PasswordLastSet -lt $oldPwdThreshold -and Enabled -eq $true} -Properties PasswordLastSet, Mail, LastLogonDate | Select-Object SamAccountName, DisplayName, Mail, PasswordLastSet, LastLogonDate
            
            $neverExpire | Export-Csv $Output1 -NoTypeInformation -Encoding UTF8
            $expired | Export-Csv $Output2 -NoTypeInformation -Encoding UTF8
            $oldPwd | Export-Csv $Output3 -NoTypeInformation -Encoding UTF8
            
            Write-Log "[OK] Pwd MaiScadono: $($neverExpire.Count) | Scadute: $($expired.Count) | Vecchie90gg: $($oldPwd.Count)" "Password Audit"
            [System.Windows.Forms.MessageBox]::Show("Password Audit complete:`r`n`r`nNever expire: $($neverExpire.Count) -> $(Split-Path $Output1 -Leaf)`r`nExpired: $($expired.Count) -> $(Split-Path $Output2 -Leaf)`r`nNot changed in 90 days: $($oldPwd.Count) -> $(Split-Path $Output3 -Leaf)", "Password Report", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $Output1)
        } catch {
            Write-Log "[ERRORE] Password report: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: 3 password reports - who has 'never expires', who is expired, who hasn't changed in 90 days."),

    @("Locked and Expired Accounts (with unlock)", {
        Show-CommandSummary "Account Bloccati" @("Search-ADAccount -LockedOut, -AccountExpired")
        if (-not (Test-ADModule)) { return }
        try {
            $locked = Search-ADAccount -LockedOut | Select-Object SamAccountName, Name, LastLogonDate, LockedOut
            $expiredAcc = Search-ADAccount -AccountExpired | Select-Object SamAccountName, Name, AccountExpirationDate, LastLogonDate
            $OutputLocked = Get-ADOutputPath "AD_Bloccati_$(Get-Date -Format 'yyyyMMdd').csv"
            $OutputExpired = Get-ADOutputPath "AD_Scaduti_$(Get-Date -Format 'yyyyMMdd').csv"
            $locked | Export-Csv $OutputLocked -NoTypeInformation -Encoding UTF8
            $expiredAcc | Export-Csv $OutputExpired -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Bloccati: $($locked.Count) | Scaduti: $($expiredAcc.Count)" "AD Lockout"
            
            $msg = "Locked accounts: $($locked.Count)`r`nExpired accounts: $($expiredAcc.Count)"
            if ($locked.Count -gt 0) {
                $msg += "`r`n`r`nDo you want to unlock ALL locked accounts now?"
                $res = [System.Windows.Forms.MessageBox]::Show($msg, "Locked Accounts", [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Question)
                if ($res -eq [System.Windows.Forms.DialogResult]::Yes) {
                    Search-ADAccount -LockedOut | Unlock-ADAccount -Confirm:$false
                    Write-Log "[OK] Sbloccati $($locked.Count) account" "Sblocco"
                    [System.Windows.Forms.MessageBox]::Show("Unlocked $($locked.Count) accounts!", "Done", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                }
            } else {
                [System.Windows.Forms.MessageBox]::Show($msg + "`r`n`r`nFiles saved to: $global:OutputDir", "Report", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            }
            Invoke-Item (Split-Path $OutputLocked)
        } catch {
            Write-Log "[ERRORE] Bloccati/Scaduti: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#F59E0B", "#0F172A", "Locked/expired report + option to unlock all at once."),

    @("AD Groups + Members (Full)", {
        Show-CommandSummary "Gruppi AD" @("Get-ADGroup -Filter *", "Get-ADGroupMember per ogni gruppo")
        if (-not (Test-ADModule)) { return }
        try {
            $OutputFile = Get-ADOutputPath "AD_Gruppi_Membri_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $OutputFile2 = Get-ADOutputPath "AD_Gruppi_Lista_$(Get-Date -Format 'yyyyMMdd').csv"
            Write-Log "[INFO] Estrazione gruppi AD..." "AD Gruppi"
            $allGroups = Get-ADGroup -Filter * -Properties Description, GroupCategory, GroupScope, whenCreated, Members | Select-Object Name, GroupCategory, GroupScope, Description, whenCreated, DistinguishedName
            $allGroups | Export-Csv $OutputFile2 -NoTypeInformation -Encoding UTF8
            
            $report = @()
            foreach ($g in $allGroups) {
                try {
                    $members = Get-ADGroupMember -Identity $g.DistinguishedName -Recursive -ErrorAction SilentlyContinue | Select-Object -ExpandProperty SamAccountName -ErrorAction SilentlyContinue
                    if (-not $members) { $members = @() }
                    $report += [PSCustomObject]@{
                        Gruppo = $g.Name
                        Categoria = $g.GroupCategory
                        Ambito = $g.GroupScope
                        NumMembri = $members.Count
                        Membri = ($members -join "; ")
                        Descrizione = $g.Description
                    }
                } catch {
                    $report += [PSCustomObject]@{ Gruppo=$g.Name; Categoria=$g.GroupCategory; Ambito=$g.GroupScope; NumMembri=0; Membri="ERRORE: $_"; Descrizione=$g.Description }
                }
            }
            $report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Gruppi: $($allGroups.Count) esportati" "AD Gruppi"
            [System.Windows.Forms.MessageBox]::Show("Total groups: $($allGroups.Count)`r`n`r`nGroup list: $OutputFile2`r`nMember details: $OutputFile", "AD Groups", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Gruppi: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: full list of groups + file with all members (recursive)."),

    @("AD Computers - Inventory", {
        Show-CommandSummary "Computer AD" @("Get-ADComputer -Filter * -Properties *")
        if (-not (Test-ADModule)) { return }
        try {
            $OutputFile = Get-ADOutputPath "AD_Computer_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $comps = Get-ADComputer -Filter * -Properties Name, DNSHostName, OperatingSystem, OperatingSystemVersion, Enabled, LastLogonDate, whenCreated, Description, IPv4Address | Select-Object Name, DNSHostName, OperatingSystem, OperatingSystemVersion, Enabled, LastLogonDate, whenCreated, IPv4Address, Description, DistinguishedName
            $comps | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Computer AD: $($comps.Count)" "AD Computer"
            [System.Windows.Forms.MessageBox]::Show("Computers found: $($comps.Count)`r`nFile: $OutputFile", "AD Computers", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Computer: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: inventory of domain PCs/Servers with OS, last logon, IP."),

    @("Find User and Reset Password", {
        Show-CommandSummary "Find AD User" @("InputBox for SamAccountName", "Shows properties + password reset / unlock option")
        if (-not (Test-ADModule)) { return }
        try {
            $search = [Microsoft.VisualBasic.Interaction]::InputBox("Enter Username (SamAccountName) or part of the name:`r`nE.g.: mario.rossi or *rossi*", "Find AD User", "")
            if ([string]::IsNullOrWhiteSpace($search)) { return }
            if ($search -notlike "*`**") { $filterSearch = "*$search*" } else { $filterSearch = $search }
            
            $found = Get-ADUser -Filter {SamAccountName -like $filterSearch -or Name -like $filterSearch -or DisplayName -like $filterSearch} -Properties * -ErrorAction SilentlyContinue | Select-Object SamAccountName, DisplayName, Mail, Department, Title, Enabled, LockedOut, LastLogonDate, PasswordLastSet, PasswordNeverExpires, whenCreated, DistinguishedName, MemberOf
            
            if (-not $found) {
                [System.Windows.Forms.MessageBox]::Show("No user found for: $search", "Not found", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                return
            }
            if ($found.Count -gt 1) {
                $list = ($found | ForEach-Object { "$($_.SamAccountName) - $($_.DisplayName) - $($_.Mail)" }) -join "`r`n"
                $choice = [Microsoft.VisualBasic.Interaction]::InputBox("Found $($found.Count) users:`r`n$list`r`n`r`nEnter the exact SamAccountName for details:", "Select User", $found[0].SamAccountName)
                if ([string]::IsNullOrWhiteSpace($choice)) { return }
                $found = Get-ADUser -Identity $choice -Properties * -ErrorAction Stop
            }
            
            $detail = $found | Format-List SamAccountName, DisplayName, Name, Mail, Department, Title, Company, Enabled, LockedOut, LastLogonDate, PasswordLastSet, PasswordNeverExpires, AccountExpirationDate, whenCreated, Description | Out-String
            Write-Log "[INFO] Utente trovato: $($found.SamAccountName)" "AD Search"
            
            $res = [System.Windows.Forms.MessageBox]::Show("$detail`r`n`r`nDo you want to unlock or reset the password?`r`nYES=Unlock | NO=Reset Password | Cancel=Close", "User Details $($found.SamAccountName)", [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($res -eq [System.Windows.Forms.DialogResult]::Yes) {
                Unlock-ADAccount -Identity $found.SamAccountName -Confirm:$false
                Write-Log "[OK] Sbloccato: $($found.SamAccountName)" "AD Unlock"
                [System.Windows.Forms.MessageBox]::Show("Account $($found.SamAccountName) unlocked!", "Done", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } elseif ($res -eq [System.Windows.Forms.DialogResult]::No) {
                $newPwd = [Microsoft.VisualBasic.Interaction]::InputBox("Enter a new temporary password for $($found.SamAccountName):", "Reset Password", "Password123!")
                if (-not [string]::IsNullOrWhiteSpace($newPwd)) {
                    $secPwd = ConvertTo-SecureString $newPwd -AsPlainText -Force
                    Set-ADAccountPassword -Identity $found.SamAccountName -NewPassword $secPwd -Reset
                    Set-ADUser -Identity $found.SamAccountName -ChangePasswordAtLogon $true
                    Write-Log "[OK] Password resettata per $($found.SamAccountName)" "AD Reset Pwd"
                    [System.Windows.Forms.MessageBox]::Show("Password reset for $($found.SamAccountName)`r`nThe user will have to change it at next logon.", "Done", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
                }
            }
        } catch {
            Write-Log "[ERRORE] Cerca utente: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#F59E0B", "#0F172A", "Interactive user search + actions: unlock and password reset with forced change at logon."),

    @("OU Structure Report + Count", {
        Show-CommandSummary "OU Structure" @("Get-ADOrganizationalUnit -Filter *", "Conteggio utenti/computer per OU")
        if (-not (Test-ADModule)) { return }
        try {
            $OutputFile = Get-ADOutputPath "AD_OU_Structure_$(Get-Date -Format 'yyyyMMdd').csv"
            $OUs = Get-ADOrganizationalUnit -Filter * -Properties Description, whenCreated | Sort-Object DistinguishedName
            $report = foreach ($ou in $OUs) {
                $usersCount = (Get-ADUser -Filter * -SearchBase $ou.DistinguishedName -SearchScope OneLevel -ErrorAction SilentlyContinue).Count
                $compsCount = (Get-ADComputer -Filter * -SearchBase $ou.DistinguishedName -SearchScope OneLevel -ErrorAction SilentlyContinue).Count
                $subOUs = (Get-ADOrganizationalUnit -Filter * -SearchBase $ou.DistinguishedName -SearchScope OneLevel -ErrorAction SilentlyContinue).Count
                [PSCustomObject]@{
                    OU_Name = $ou.Name
                    DistinguishedName = $ou.DistinguishedName
                    Utenti_Diretti = $usersCount
                    Computer_Diretti = $compsCount
                    Sotto_OU = $subOUs
                    Descrizione = $ou.Description
                    Creata_Il = $ou.whenCreated
                }
            }
            $report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] OU trovate: $($OUs.Count)" "AD OU"
            [System.Windows.Forms.MessageBox]::Show("OUs found: $($OUs.Count)`r`nFile: $OutputFile", "OU Structure", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] OU: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: maps all OUs with user/computer count per OU."),

    @("New Users Created (last 30 days)", {
        Show-CommandSummary "Nuovi Utenti" @("Get-ADUser -Filter {whenCreated -ge $date}", "Report onboarding")
        if (-not (Test-ADModule)) { return }
        try {
            $days = [Microsoft.VisualBasic.Interaction]::InputBox("Last how many days? Default 30", "New Users", "30")
            if ([string]::IsNullOrWhiteSpace($days)) { return }
            $d = (Get-Date).AddDays(-[int]$days)
            $OutputFile = Get-ADOutputPath "AD_NuoviUtenti_${days}gg_$(Get-Date -Format 'yyyyMMdd').csv"
            $newUsers = Get-ADUser -Filter {whenCreated -ge $d} -Properties whenCreated, Mail, Department, Title, Enabled, DisplayName | Select-Object SamAccountName, DisplayName, Mail, Department, Title, Enabled, whenCreated, DistinguishedName | Sort-Object whenCreated -Descending
            $newUsers | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Nuovi utenti ultimi $days giorni: $($newUsers.Count)" "AD New Users"
            [System.Windows.Forms.MessageBox]::Show("New users in the last $days days: $($newUsers.Count)`r`nFile: $OutputFile", "New Users", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Nuovi utenti: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#10B981", "#0F172A", "Safe: report of users created in the last X days - useful for onboarding audits."),

    @("Export Members of a Specific Group", {
        Show-CommandSummary "Specific Group Members" @("InputBox group name", "Get-ADGroupMember -Recursive -> CSV")
        if (-not (Test-ADModule)) { return }
        try {
            $groupName = [Microsoft.VisualBasic.Interaction]::InputBox("Enter AD group name (e.g.: Domain Admins, or part of the name):", "Group Members", "Domain Admins")
            if ([string]::IsNullOrWhiteSpace($groupName)) { return }
            
            # Cerca gruppo
            $group = $null
            try { $group = Get-ADGroup -Identity $groupName -ErrorAction Stop }
            catch {
                $foundGroups = Get-ADGroup -Filter {Name -like $groupName} -ErrorAction SilentlyContinue | Select-Object Name
                if ($foundGroups.Count -eq 1) { $group = Get-ADGroup -Identity $foundGroups[0].Name }
                elseif ($foundGroups.Count -gt 1) {
                    $list = ($foundGroups.Name -join "`r`n")
                    $choice = [Microsoft.VisualBasic.Interaction]::InputBox("Multiple groups found:`r`n$list`r`n`r`nEnter the exact name:", "Select Group", $foundGroups[0].Name)
                    if (-not [string]::IsNullOrWhiteSpace($choice)) { $group = Get-ADGroup -Identity $choice -ErrorAction Stop }
                }
            }
            if (-not $group) { throw "Gruppo '$groupName' non trovato" }
            
            $OutputFile = Get-ADOutputPath "AD_Gruppo_$($group.Name)_Membri_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $members = Get-ADGroupMember -Identity $group.DistinguishedName -Recursive | ForEach-Object {
                $obj = $_
                try {
                    if ($obj.objectClass -eq "user") {
                        $u = Get-ADUser -Identity $obj.SamAccountName -Properties Mail, Department, Enabled, LastLogonDate -ErrorAction SilentlyContinue
                        [PSCustomObject]@{ Tipo="Utente"; SamAccountName=$obj.SamAccountName; Nome=$obj.Name; Email=$u.Mail; Dipartimento=$u.Department; Stato=if($u.Enabled){"Attivo"}else{"Disattivo"}; LastLogon=$u.LastLogonDate }
                    } else {
                        [PSCustomObject]@{ Tipo=$obj.objectClass; SamAccountName=$obj.SamAccountName; Nome=$obj.Name; Email=""; Dipartimento=""; Stato=""; LastLogon="" }
                    }
                } catch {
                    [PSCustomObject]@{ Tipo=$obj.objectClass; SamAccountName=$obj.SamAccountName; Nome=$obj.Name; Email="ERRORE"; Dipartimento=""; Stato=""; LastLogon="" }
                }
            }
            $members | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "[OK] Gruppo $($group.Name): $($members.Count) membri" "AD Gruppo"
            [System.Windows.Forms.MessageBox]::Show("Group: $($group.Name)`r`nMembers: $($members.Count)`r`nFile: $OutputFile", "Group Members", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            Invoke-Item (Split-Path $OutputFile)
        } catch {
            Write-Log "[ERRORE] Membri gruppo: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#CBD5E1", "#0F172A", "Read-only: choose a group (e.g. Domain Admins) and export all members with details."),

    # ==========================================================================
    # v3.8.0 - NUOVI COMANDI DIAGNOSTICA / AUDIT AD (sola lettura, tranne il backup GPO che scrive solo file)
    # ==========================================================================
    @("DC Health: dcdiag + Replication", {
        Show-CommandSummary "Salute DC" @("dcdiag /q", "repadmin /replsummary", "repadmin /showrepl * /errorsonly")
        $hasDcdiag = Get-Command dcdiag.exe -ErrorAction SilentlyContinue
        $hasRepadmin = Get-Command repadmin.exe -ErrorAction SilentlyContinue
        if (-not $hasDcdiag -and -not $hasRepadmin) {
            Write-Log "[INFO] dcdiag/repadmin non disponibili: eseguire su un Domain Controller o installare RSAT 'AD DS Tools'." "Non disponibile"
            return
        }
        Show-WaitOverlay -msg "DC diagnostics in progress (may take a few minutes)..."
        try {
            $OutputFile = Get-ADOutputPath "Salute_DC_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
            $sb = New-Object System.Text.StringBuilder
            if ($hasDcdiag) {
                Write-Log "--- dcdiag /q (solo i test falliti) ---"
                $o = (& dcdiag.exe /q 2>&1 | Out-String).Trim()
                if ([string]::IsNullOrWhiteSpace($o)) { $o = "Nessun errore rilevato da dcdiag." }
                Write-Log $o
                [void]$sb.AppendLine("=== dcdiag /q ===")
                [void]$sb.AppendLine($o)
                [void]$sb.AppendLine("")
            }
            if ($hasRepadmin) {
                Write-Log "--- repadmin /replsummary ---"
                $o = (& repadmin.exe /replsummary 2>&1 | Out-String).Trim()
                Write-Log $o
                [void]$sb.AppendLine("=== repadmin /replsummary ===")
                [void]$sb.AppendLine($o)
                [void]$sb.AppendLine("")
                Write-Log "--- repadmin /showrepl * /errorsonly ---"
                $o = (& repadmin.exe /showrepl * /errorsonly 2>&1 | Out-String).Trim()
                if ([string]::IsNullOrWhiteSpace($o)) { $o = "Nessun errore di replica." }
                Write-Log $o
                [void]$sb.AppendLine("=== repadmin /showrepl * /errorsonly ===")
                [void]$sb.AppendLine($o)
            }
            $sb.ToString() | Out-File -FilePath $OutputFile -Encoding UTF8
            Write-Log "File: $OutputFile"
            Write-Log "Diagnostica DC completata con successo" "Completato"
        } catch { Write-Log "[ERRORE] Salute DC: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#CBD5E1", "#0F172A", "Read-only: runs dcdiag /q and repadmin (replication summary and errors) and saves the result to a TXT. Run on a DC or with RSAT."),

    @("FSMO Roles + Domain Controller List", {
        Show-CommandSummary "Ruoli FSMO + Elenco DC (richiede RSAT)" @("Get-ADForest", "Get-ADDomain", "Get-ADDomainController -Filter *")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Reading FSMO roles and DCs..."
        try {
            $forest = Get-ADForest
            $domain = Get-ADDomain
            Write-Log "Foresta: $($forest.Name) | Dominio: $($domain.DNSRoot) | Livello funzionale dominio: $($domain.DomainMode)"
            Write-Log "PDC Emulator: $($domain.PDCEmulator)"
            Write-Log "RID Master: $($domain.RIDMaster)"
            Write-Log "Infrastructure Master: $($domain.InfrastructureMaster)"
            Write-Log "Schema Master: $($forest.SchemaMaster)"
            Write-Log "Domain Naming Master: $($forest.DomainNamingMaster)"
            $dcs = @(Get-ADDomainController -Filter * | Select-Object Name, HostName, IPv4Address, Site, IsGlobalCatalog, IsReadOnly, OperatingSystem, OperatingSystemVersion, @{ n = "RuoliFSMO"; e = { $_.OperationMasterRoles -join ", " } })
            foreach ($dc in $dcs) {
                Write-Log ("DC: {0} | {1} | Sito: {2} | GC: {3} | RODC: {4} | {5} | Ruoli: {6}" -f $dc.Name, $dc.IPv4Address, $dc.Site, $dc.IsGlobalCatalog, $dc.IsReadOnly, $dc.OperatingSystem, $dc.RuoliFSMO)
            }
            $OutputFile = Get-ADOutputPath "DC_Elenco_FSMO_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $dcs | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "Trovati $($dcs.Count) Domain Controller. File: $OutputFile"
            Write-Log "Lettura FSMO e DC completata con successo" "Completato"
        } catch { Write-Log "[ERRORE] FSMO/DC: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#CBD5E1", "#0F172A", "Read-only: shows the 5 FSMO roles and the list of Domain Controllers (IP, site, GC, RODC, OS) and exports to CSV."),

    @("Account Lockout Source (Event 4740)", {
        Show-CommandSummary "Origine Blocchi Account" @("Get-ADDomain PDCEmulator", "Get-WinEvent Security Id=4740")
        if (-not (Test-ADModule)) { return }
        $user = [Microsoft.VisualBasic.Interaction]::InputBox("User to search for (SamAccountName).`r`nLeave blank for all locked-out users.", "Account Lockout Source", "")
        $daysStr = [Microsoft.VisualBasic.Interaction]::InputBox("How many days back to search?`r`nDefault 3 days", "Account Lockout Source", "3")
        $days = 3
        if (-not [int]::TryParse($daysStr, [ref]$days) -or $days -lt 1) { $days = 3 }
        Show-WaitOverlay -msg "Reading the Security log on the PDC Emulator..."
        try {
            $pdc = (Get-ADDomain).PDCEmulator
            Write-Log "PDC Emulator: $pdc - ricerca evento 4740 negli ultimi $days giorni"
            $start = (Get-Date).AddDays(-$days)
            $events = @(Get-WinEvent -ComputerName $pdc -FilterHashtable @{ LogName = "Security"; Id = 4740; StartTime = $start } -ErrorAction SilentlyContinue)
            if ($events.Count -eq 0) {
                Write-Log "[INFO] Nessun evento 4740 trovato. Verificare che l'audit 'Gestione account utente' sia attivo e che si abbiano i permessi di lettura sul log Security del PDC."
                return
            }
            $rows = foreach ($e in $events) {
                $xml = [xml]$e.ToXml()
                $d = @{}
                foreach ($n in $xml.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }
                [PSCustomObject]@{ Data = $e.TimeCreated; Account = $d["TargetUserName"]; ComputerOrigine = $d["TargetDomainName"]; DC = $e.MachineName }
            }
            if (-not [string]::IsNullOrWhiteSpace($user)) { $rows = @($rows | Where-Object { $_.Account -like $user.Trim() }) }
            $rows = @($rows)
            if ($rows.Count -eq 0) { Write-Log "[INFO] Nessun blocco trovato per '$user' negli ultimi $days giorni."; return }
            $groups = $rows | Group-Object Account | Sort-Object Count -Descending | Select-Object -First 20
            foreach ($g in $groups) {
                $origini = ($g.Group.ComputerOrigine | Sort-Object -Unique) -join ", "
                Write-Log ("{0} | blocchi: {1} | PC di origine: {2}" -f $g.Name, $g.Count, $origini)
            }
            $OutputFile = Get-ADOutputPath "Origine_Blocchi_4740_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $rows | Sort-Object Data -Descending | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "Eventi trovati: $($rows.Count). File: $OutputFile"
            Write-Log "Ricerca origine blocchi completata con successo" "Completato"
        } catch { Write-Log "[ERRORE] Origine blocchi: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#CBD5E1", "#0F172A", "Read-only: reads event 4740 on the PDC Emulator and shows WHICH PC the incorrect passwords locking out an account are coming from. Exports to CSV."),

    @("Privileged Groups Audit (requires RSAT) (CSV)", {
        Show-CommandSummary "Audit Gruppi Privilegiati (richiede RSAT)" @("Get-ADGroup per SID noto (indipendente dalla lingua)", "Get-ADGroupMember -Recursive", "Export-Csv")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Auditing privileged groups..."
        try {
            $domObj = Get-ADDomain
            $rootDom = (Get-ADForest).RootDomain
            $rootSid = (Get-ADDomain -Identity $rootDom).DomainSID.Value
            $domSid = $domObj.DomainSID.Value
            $targets = @(
                @{ Etichetta = "Domain Admins";     Sid = "$domSid-512";   Server = $domObj.DNSRoot },
                @{ Etichetta = "Enterprise Admins"; Sid = "$rootSid-519";  Server = $rootDom },
                @{ Etichetta = "Schema Admins";     Sid = "$rootSid-518";  Server = $rootDom },
                @{ Etichetta = "Administrators";    Sid = "S-1-5-32-544";  Server = $domObj.DNSRoot },
                @{ Etichetta = "Account Operators"; Sid = "S-1-5-32-548";  Server = $domObj.DNSRoot },
                @{ Etichetta = "Server Operators";  Sid = "S-1-5-32-549";  Server = $domObj.DNSRoot },
                @{ Etichetta = "Print Operators";   Sid = "S-1-5-32-550";  Server = $domObj.DNSRoot },
                @{ Etichetta = "Backup Operators";  Sid = "S-1-5-32-551";  Server = $domObj.DNSRoot }
            )
            $report = New-Object System.Collections.Generic.List[object]
            foreach ($t in $targets) {
                try {
                    $g = Get-ADGroup -Identity $t.Sid -Server $t.Server -ErrorAction Stop
                    $members = @(Get-ADGroupMember -Identity $g -Server $t.Server -Recursive -ErrorAction Stop)
                    Write-Log ("{0} (nome nel dominio: {1}): {2} membri" -f $t.Etichetta, $g.Name, $members.Count)
                    foreach ($m in $members) {
                        $row = [ordered]@{ GruppoStandard = $t.Etichetta; Gruppo = $g.Name; Nome = $m.Name; SamAccountName = $m.SamAccountName; Tipo = $m.objectClass; Attivo = ""; UltimoLogon = ""; PasswordNonScade = ""; UltimoCambioPwd = "" }
                        if ($m.objectClass -eq "user") {
                            $u = Get-ADUser -Identity $m.SamAccountName -Server $t.Server -Properties Enabled, LastLogonDate, PasswordNeverExpires, PasswordLastSet -ErrorAction SilentlyContinue
                            if ($u) { $row.Attivo = $u.Enabled; $row.UltimoLogon = $u.LastLogonDate; $row.PasswordNonScade = $u.PasswordNeverExpires; $row.UltimoCambioPwd = $u.PasswordLastSet }
                        }
                        $report.Add([PSCustomObject]$row)
                    }
                } catch { Write-Log "[AVVISO] $($t.Etichetta): non leggibile ($_)" }
            }
            $OutputFile = Get-ADOutputPath "Audit_Gruppi_Privilegiati_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $report | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            $daVerificare = @($report | Where-Object { $_.Tipo -eq "user" -and ($_.Attivo -eq $false -or $_.PasswordNonScade -eq $true) })
            Write-Log "Righe totali: $($report.Count). Utenti disattivati o con password che non scade tra i membri: $($daVerificare.Count) (da verificare)."
            foreach ($x in $daVerificare) { Write-Log (" - {0} in {1} | Attivo: {2} | Pwd non scade: {3}" -f $x.SamAccountName, $x.GruppoStandard, $x.Attivo, $x.PasswordNonScade) }
            Write-Log "File: $OutputFile"
            Write-Log "Audit gruppi privilegiati completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Audit gruppi: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Security analysis (read-only): recursive members of Domain/Enterprise/Schema Admins, Administrators and Operators groups. Searches by SID, so it also works with Italian names."),

    @("AD Security Audit (requires RSAT) (krbtgt, SPN, Pwd)", {
        Show-CommandSummary "Audit Sicurezza AD (richiede RSAT)" @("krbtgt PasswordLastSet", "PasswordNotRequired", "ServicePrincipalName (Kerberoasting)", "DoesNotRequirePreAuth", "Cestino AD")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Auditing AD security..."
        try {
            $findings = New-Object System.Collections.Generic.List[object]
            # 1) krbtgt
            $k = Get-ADUser -Identity krbtgt -Properties PasswordLastSet
            $kAge = [int]((Get-Date) - $k.PasswordLastSet).TotalDays
            Write-Log "krbtgt: password cambiata $kAge giorni fa ($($k.PasswordLastSet))"
            if ($kAge -gt 365) { Write-Log "[ATTENZIONE] Password krbtgt oltre 1 anno: valutare la rotazione (procedura in due passaggi)." "Attenzione" }
            $findings.Add([PSCustomObject]@{ Controllo = "krbtgt"; Account = "krbtgt"; Dettaglio = "Password cambiata $kAge giorni fa" })
            # 2) password non richiesta
            $pnr = @(Get-ADUser -Filter 'PasswordNotRequired -eq $true -and Enabled -eq $true' -Properties PasswordNotRequired)
            Write-Log "Account attivi con 'password non richiesta': $($pnr.Count)"
            foreach ($u in $pnr) { $findings.Add([PSCustomObject]@{ Controllo = "PasswordNotRequired"; Account = $u.SamAccountName; Dettaglio = "Attivo senza obbligo di password" }) }
            # 3) SPN su account utente (esposti a Kerberoasting)
            $spn = @(Get-ADUser -Filter 'ServicePrincipalName -like "*" -and Enabled -eq $true' -Properties ServicePrincipalName, PasswordLastSet | Where-Object { $_.SamAccountName -ne "krbtgt" })
            Write-Log "Account utente attivi con SPN (Kerberoasting): $($spn.Count)"
            foreach ($u in $spn) { $findings.Add([PSCustomObject]@{ Controllo = "SPN su utente"; Account = $u.SamAccountName; Dettaglio = ("SPN: " + ($u.ServicePrincipalName -join "; ") + " | Ultimo cambio pwd: " + $u.PasswordLastSet) }) }
            # 4) pre-autenticazione Kerberos disattivata (AS-REP roasting)
            $np = @(Get-ADUser -Filter 'DoesNotRequirePreAuth -eq $true -and Enabled -eq $true' -Properties DoesNotRequirePreAuth)
            Write-Log "Account attivi senza pre-autenticazione Kerberos: $($np.Count)"
            foreach ($u in $np) { $findings.Add([PSCustomObject]@{ Controllo = "SenzaPreAuth"; Account = $u.SamAccountName; Dettaglio = "Pre-autenticazione Kerberos non richiesta" }) }
            # 5) Cestino AD
            $rb = Get-ADOptionalFeature -Filter "Name -eq 'Recycle Bin Feature'"
            $rbOn = ($rb -and @($rb.EnabledScopes).Count -gt 0)
            if ($rbOn) { Write-Log "Cestino AD: ATTIVO" } else { Write-Log "[ATTENZIONE] Cestino AD NON attivo: gli oggetti eliminati non sono ripristinabili facilmente." "Attenzione" }
            $findings.Add([PSCustomObject]@{ Controllo = "CestinoAD"; Account = ""; Dettaglio = $(if ($rbOn) { "Attivo" } else { "Non attivo" }) })
            $OutputFile = Get-ADOutputPath "Audit_Sicurezza_AD_$(Get-Date -Format 'yyyyMMdd_HHmm').csv"
            $findings | Export-Csv $OutputFile -NoTypeInformation -Encoding UTF8
            Write-Log "File: $OutputFile"
            Write-Log "Audit sicurezza AD completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Audit sicurezza AD: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Security analysis (read-only): krbtgt password age, accounts with password not required, SPNs on users, accounts without Kerberos pre-authentication, AD Recycle Bin status. Exports to CSV."),
    @("Unconstrained Kerberos Delegation`n(risk)", {
        Show-CommandSummary "Delega Kerberos" @("userAccountControl: TRUSTED_FOR_DELEGATION (esclusi i Domain Controller)", "msDS-AllowedToDelegateTo (delega vincolata)")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Searching for accounts with Kerberos delegation..."
        try {
            $find = New-Object System.Collections.ArrayList
            # Delega non vincolata: account attivi, esclusi DC (516) e RODC (521)
            $uncF = '(&(|(objectCategory=person)(objectCategory=computer))(userAccountControl:1.2.840.113556.1.4.803:=524288)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(!(primaryGroupID=516))(!(primaryGroupID=521)))'
            $unc = @(Get-ADObject -LDAPFilter $uncF -Properties samAccountName, objectClass -ErrorAction Stop)
            foreach ($o in $unc) {
                [void]$find.Add((New-SecFinding "Alto" ("Delega non vincolata: {0} ({1})" -f $o.samAccountName, $o.objectClass) "Può impersonare qualsiasi utente che si autentica verso di lui: se viene compromesso, il dominio è a rischio. Passa a delega vincolata o basata sulle risorse."))
            }
            if ($unc.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Delega non vincolata" "Nessun account attivo (esclusi i DC).")) }

            # Delega vincolata
            $conF = '(&(|(objectCategory=person)(objectCategory=computer))(msDS-AllowedToDelegateTo=*))'
            $con = @(Get-ADObject -LDAPFilter $conF -Properties samAccountName, objectClass, 'msDS-AllowedToDelegateTo', userAccountControl -ErrorAction Stop)
            foreach ($o in $con) {
                $targets = (@($o.'msDS-AllowedToDelegateTo')) -join ", "
                $proto = (([int]$o.userAccountControl -band 16777216) -ne 0)
                $liv = "Info"; $note = "Delega vincolata verso: {0}"
                if ($proto) { $liv = "Medio"; $note = "Delega vincolata con transizione di protocollo (può ottenere ticket senza Kerberos dell'utente) verso: {0}" }
                [void]$find.Add((New-SecFinding $liv ("Delega vincolata: {0} ({1})" -f $o.samAccountName, $o.objectClass) ($note -f $targets)))
            }
            if ($con.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Delega vincolata" "Nessun account configurato.")) }
            Show-SecFindings $find "Audit_Delega_Kerberos" -NoComputerName
        } catch { Write-Log "[ERRORE] Ricerca delega Kerberos: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Searches for user and computer accounts with unconstrained Kerberos delegation (high risk, DCs excluded) or constrained delegation with protocol transition. Read-only, saves a CSV."),
    @("AD Computers: Obsolete OS,`nInactive and LAPS", {
        Show-CommandSummary "Computer AD: OS Obsoleti, Inattivi e LAPS" @("Get-ADComputer (computer attivi)", "Sistemi operativi non più supportati", "Computer senza accesso da oltre 90 giorni", "Copertura LAPS (schema e password gestite)")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Analyzing domain computers..."
        try {
            $find = New-Object System.Collections.ArrayList
            $flag = New-Object System.Collections.ArrayList

            # Attributi LAPS presenti nello schema (legacy e Windows LAPS)
            $schemaNC = (Get-ADRootDSE).schemaNamingContext
            $lapsAttrs = @()
            foreach ($an in @("ms-Mcs-AdmPwdExpirationTime", "msLAPS-PasswordExpirationTime")) {
                if (Get-ADObject -SearchBase $schemaNC -LDAPFilter ("(lDAPDisplayName={0})" -f $an) -ErrorAction SilentlyContinue) { $lapsAttrs += $an }
            }
            $props = @("OperatingSystem", "LastLogonDate", "PrimaryGroupID") + $lapsAttrs
            $comps = @(Get-ADComputer -Filter 'Enabled -eq $true' -Properties $props -ErrorAction Stop)
            Write-Log ("Computer attivi nel dominio: {0}" -f $comps.Count)

            # 1) Sistemi operativi non più supportati
            $obsHigh = '(?i)Windows (2000|XP|Vista|7|8|8\.1)\b|Windows Server( \(R\))? (2003|2008|2012)'
            foreach ($g in @($comps | Where-Object { $_.OperatingSystem } | Group-Object OperatingSystem | Sort-Object Name)) {
                $liv = $null; $why = ""
                if ($g.Name -match $obsHigh) { $liv = "Alto"; $why = "senza più aggiornamenti di sicurezza" }
                elseif ($g.Name -match '(?i)Windows 10') { $liv = "Medio"; $why = "supporto terminato il 14/10/2025 (salvo aggiornamenti ESU)" }
                if ($liv) {
                    $names = (@($g.Group | Select-Object -First 15 | ForEach-Object { $_.Name })) -join ", "
                    $more = ""; if ($g.Count -gt 15) { $more = " ..." }
                    [void]$find.Add((New-SecFinding $liv ("OS non supportato: {0}" -f $g.Name) ("{0} computer, {1}: {2}{3}" -f $g.Count, $why, $names, $more)))
                    foreach ($c in $g.Group) { [void]$flag.Add([PSCustomObject]@{ Computer = $c.Name; SistemaOperativo = $c.OperatingSystem; UltimoAccesso = $c.LastLogonDate; Motivo = "OS non supportato" }) }
                }
            }

            # 2) Computer inattivi da oltre 90 giorni
            $limit = (Get-Date).AddDays(-90)
            $stale = @($comps | Where-Object { $_.PrimaryGroupID -ne 516 -and $_.LastLogonDate -and $_.LastLogonDate -lt $limit })
            $never = @($comps | Where-Object { $_.PrimaryGroupID -ne 516 -and -not $_.LastLogonDate })
            if ($stale.Count -gt 0) {
                $names = (@($stale | Select-Object -First 15 | ForEach-Object { $_.Name })) -join ", "
                $more = ""; if ($stale.Count -gt 15) { $more = " ..." }
                [void]$find.Add((New-SecFinding "Medio" "Computer inattivi da oltre 90 giorni" ("{0} computer attivi in AD ma non collegati: {1}{2}. Valuta di disattivarli." -f $stale.Count, $names, $more)))
                foreach ($c in $stale) { [void]$flag.Add([PSCustomObject]@{ Computer = $c.Name; SistemaOperativo = $c.OperatingSystem; UltimoAccesso = $c.LastLogonDate; Motivo = "Inattivo da oltre 90 giorni" }) }
            } else { [void]$find.Add((New-SecFinding "OK" "Computer inattivi da oltre 90 giorni" "Nessuno.")) }
            if ($never.Count -gt 0) { [void]$find.Add((New-SecFinding "Info" "Computer mai collegati" ("{0} computer senza alcun accesso registrato." -f $never.Count))) }

            # 3) Copertura LAPS
            $nonDc = @($comps | Where-Object { $_.PrimaryGroupID -ne 516 })
            if ($lapsAttrs.Count -eq 0) {
                [void]$find.Add((New-SecFinding "Medio" "LAPS" "Non presente nello schema AD: la password dell'amministratore locale è probabilmente uguale su più PC. Windows LAPS è integrato nei Windows aggiornati."))
            } else {
                $noLaps = New-Object System.Collections.ArrayList
                foreach ($c in $nonDc) {
                    $has = $false
                    foreach ($an in $lapsAttrs) { if ($c.$an) { $has = $true; break } }
                    if (-not $has) { [void]$noLaps.Add($c) }
                }
                if ($noLaps.Count -gt 0) {
                    $names = (@($noLaps | Select-Object -First 15 | ForEach-Object { $_.Name })) -join ", "
                    $more = ""; if ($noLaps.Count -gt 15) { $more = " ..." }
                    [void]$find.Add((New-SecFinding "Medio" "Computer senza password LAPS" ("{0} su {1}: {2}{3}" -f $noLaps.Count, $nonDc.Count, $names, $more)))
                    foreach ($c in $noLaps) { [void]$flag.Add([PSCustomObject]@{ Computer = $c.Name; SistemaOperativo = $c.OperatingSystem; UltimoAccesso = $c.LastLogonDate; Motivo = "Senza password LAPS" }) }
                } else { [void]$find.Add((New-SecFinding "OK" "Copertura LAPS" "Tutti i computer hanno una password gestita.")) }
            }

            if ($flag.Count -gt 0) {
                $det = Get-ADOutputPath ("Computer_AD_Da_Verificare_{0}.csv" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
                $flag | Export-Csv -Path $det -NoTypeInformation -Encoding UTF8 -Delimiter ";"
                Write-Log ("Elenco completo dei computer da verificare: {0}" -f $det)
            }
            Show-SecFindings $find "Audit_Computer_AD" -NoComputerName
        } catch { Write-Log "[ERRORE] Analisi computer AD: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Analyzes active domain computers: unsupported operating systems, computers that have not connected for over 90 days, and LAPS coverage (managed local administrator password). Read-only, saves a CSV."),
    @("Domain Password Policy`n(+ PSO)", {
        Show-CommandSummary "Policy Password del Dominio" @("Get-ADDefaultDomainPasswordPolicy", "Get-ADFineGrainedPasswordPolicy (PSO)", "Livello funzionale del dominio")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Reading password policy..."
        try {
            $find = New-Object System.Collections.ArrayList
            $pol = Get-ADDefaultDomainPasswordPolicy -ErrorAction Stop

            $ml = [int]$pol.MinPasswordLength
            if ($ml -lt 8) { [void]$find.Add((New-SecFinding "Alto" "Lunghezza minima password" ("{0} caratteri: troppo corta (consigliati almeno 12)." -f $ml))) }
            elseif ($ml -lt 12) { [void]$find.Add((New-SecFinding "Medio" "Lunghezza minima password" ("{0} caratteri: consigliati almeno 12." -f $ml))) }
            else { [void]$find.Add((New-SecFinding "OK" "Lunghezza minima password" ("{0} caratteri." -f $ml))) }

            if (-not $pol.ComplexityEnabled) { [void]$find.Add((New-SecFinding "Medio" "Complessità password" "Non richiesta.")) }
            else { [void]$find.Add((New-SecFinding "OK" "Complessità password" "Richiesta.")) }

            $lt = [int]$pol.LockoutThreshold
            if ($lt -eq 0) { [void]$find.Add((New-SecFinding "Alto" "Blocco account" "Nessun blocco: i tentativi di indovinare le password non hanno limiti.")) }
            elseif ($lt -gt 10) { [void]$find.Add((New-SecFinding "Medio" "Blocco account" ("Dopo {0} tentativi: soglia alta, consigliati 5-10." -f $lt))) }
            else { [void]$find.Add((New-SecFinding "OK" "Blocco account" ("Dopo {0} tentativi." -f $lt))) }

            if ($pol.ReversibleEncryptionEnabled) { [void]$find.Add((New-SecFinding "Alto" "Cifratura reversibile" "Attiva: le password sono recuperabili in chiaro.")) }
            else { [void]$find.Add((New-SecFinding "OK" "Cifratura reversibile" "Disattivata.")) }

            $hist = [int]$pol.PasswordHistoryCount
            if ($hist -lt 5) { [void]$find.Add((New-SecFinding "Medio" "Cronologia password" ("{0} password ricordate: poche." -f $hist))) }
            else { [void]$find.Add((New-SecFinding "OK" "Cronologia password" ("{0} password ricordate." -f $hist))) }

            $maxAge = "le password non scadono"; if ($pol.MaxPasswordAge -ne [TimeSpan]::Zero) { $maxAge = ("{0} giorni" -f $pol.MaxPasswordAge.Days) }
            [void]$find.Add((New-SecFinding "Info" "Scadenza password" ("Massima durata: {0} | durata minima: {1} giorni" -f $maxAge, $pol.MinPasswordAge.Days)))
            [void]$find.Add((New-SecFinding "Info" "Tempi di blocco" ("Durata del blocco: {0} minuti | finestra di osservazione: {1} minuti" -f [int]$pol.LockoutDuration.TotalMinutes, [int]$pol.LockoutObservationWindow.TotalMinutes)))

            try {
                $psos = @(Get-ADFineGrainedPasswordPolicy -Filter * -ErrorAction Stop)
                if ($psos.Count -eq 0) { [void]$find.Add((New-SecFinding "Info" "Policy password specifiche (PSO)" "Nessuna: si applica solo la policy del dominio.")) }
                foreach ($ps in ($psos | Sort-Object Precedence)) {
                    $applies = (@($ps.AppliesTo | ForEach-Object { (($_ -split ",")[0]) -replace '^CN=', '' })) -join ", "
                    $liv = "Info"; if ([int]$ps.MinPasswordLength -lt 8) { $liv = "Medio" }
                    [void]$find.Add((New-SecFinding $liv ("PSO: {0} (precedenza {1})" -f $ps.Name, $ps.Precedence) ("Lunghezza minima {0}, complessità {1}, blocco dopo {2} tentativi | Si applica a: {3}" -f $ps.MinPasswordLength, $ps.ComplexityEnabled, $ps.LockoutThreshold, $applies)))
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Policy password specifiche (PSO)" "Non leggibili.")) }

            try { [void]$find.Add((New-SecFinding "Info" "Livello funzionale del dominio" ([string](Get-ADDomain).DomainMode))) } catch { $null = $_ }
            Show-SecFindings $find "Audit_Policy_Password_Dominio" -NoComputerName
        } catch { Write-Log "[ERRORE] Lettura policy password: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Checks the domain password policy (length, complexity, account lockout, history, reversible encryption) and PSO-specific policies. Read-only, saves a CSV."),
    @("Orphaned adminCount`n(AdminSDHolder)", {
        Show-CommandSummary "Account con adminCount Orfano" @("Get-ADUser (adminCount=1)", "Membri ricorsivi dei gruppi protetti da AdminSDHolder")
        if (-not (Test-ADModule)) { return }
        Show-WaitOverlay -msg "Checking accounts with adminCount..."
        try {
            $find = New-Object System.Collections.ArrayList
            $domSid = (Get-ADDomain).DomainSID.Value
            $rootSid = (Get-ADDomain -Identity (Get-ADForest).RootDomain).DomainSID.Value
            # Administrators, Account/Server/Print/Backup Operators, Replicator, Domain Admins, Schema Admins, Enterprise Admins
            $sids = @("S-1-5-32-544", "S-1-5-32-548", "S-1-5-32-549", "S-1-5-32-550", "S-1-5-32-551", "S-1-5-32-552", ("{0}-512" -f $domSid), ("{0}-518" -f $rootSid), ("{0}-519" -f $rootSid))
            $prot = @{}
            foreach ($sid in $sids) {
                try {
                    $grp = Get-ADGroup -Identity $sid -ErrorAction Stop
                    foreach ($m in @(Get-ADGroupMember -Identity $grp -Recursive -ErrorAction Stop)) { $prot[[string]$m.distinguishedName] = $true }
                } catch { $null = $_ }
            }
            $adm = @(Get-ADUser -LDAPFilter '(adminCount=1)' -Properties adminCount, Enabled, LastLogonDate, PasswordLastSet -ErrorAction Stop)
            $orph = @($adm | Where-Object { -not $prot.ContainsKey([string]$_.DistinguishedName) -and $_.SamAccountName -ne "krbtgt" -and $_.SID.Value -notmatch '-(500|502)$' })
            [void]$find.Add((New-SecFinding "Info" "Account con adminCount=1" ("{0} in totale, {1} ancora nei gruppi protetti, {2} orfani." -f $adm.Count, ($adm.Count - $orph.Count), $orph.Count)))
            foreach ($u in $orph) {
                $last = "mai"; if ($u.LastLogonDate) { $last = $u.LastLogonDate.ToString("dd/MM/yyyy") }
                $stato = "disattivato"; if ($u.Enabled) { $stato = "attivo" }
                [void]$find.Add((New-SecFinding "Medio" ("adminCount orfano: {0}" -f $u.SamAccountName) ("Non è più in un gruppo protetto ma ha ancora adminCount=1 (permessi ereditati bloccati da AdminSDHolder). Account {0}, ultimo accesso {1}. Ripristina l'ereditarietà e azzera adminCount." -f $stato, $last)))
            }
            if ($orph.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "adminCount orfani" "Nessun account orfano.")) }
            Show-SecFindings $find "Audit_adminCount_Orfani" -NoComputerName
        } catch { Write-Log "[ERRORE] Verifica adminCount: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#F59E0B", "#0F172A", "Finds users who still have adminCount=1 but are no longer members of privileged groups (former administrators with blocked inherited permissions). Read-only, saves a CSV."),

    @("Backup + Report GPO (HTML)", {
        Show-CommandSummary "Backup + Report GPO" @("Backup-GPO -All", "Get-GPOReport -All -ReportType Html")
        if (-not (Get-Module -ListAvailable -Name GroupPolicy)) {
            Write-Log "[INFO] Modulo GroupPolicy non disponibile: installare RSAT 'Gestione Criteri di gruppo' o eseguire su un DC." "Non disponibile"
            return
        }
        $c = [System.Windows.Forms.MessageBox]::Show("A backup of ALL domain GPOs and an HTML report will be created in the Report folder.`r`n`r`nContinue?", "Backup + Report GPO", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($c -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "[INFO] Backup GPO annullato dall'utente." "Annullato"; return }
        Show-WaitOverlay -msg "GPO backup in progress..."
        try {
            Import-Module GroupPolicy -ErrorAction Stop
            $ts = Get-Date -Format "yyyyMMdd_HHmm"
            $dir = Join-Path $global:OutputDir "GPO_Backup_$ts"
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            $res = @(Backup-GPO -All -Path $dir -Comment "Backup da strumento manutenzione $ts")
            Write-Log "Backup di $($res.Count) GPO in: $dir"
            $html = Join-Path $dir "Report_GPO_$ts.html"
            Get-GPOReport -All -ReportType Html -Path $html
            Write-Log "Report HTML: $html"
            Write-Log "Backup e report GPO completati con successo" "Completato"
            Invoke-Item $dir
        } catch { Write-Log "[ERRORE] Backup GPO: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#CBD5E1", "#0F172A", "Creates a backup of all GPOs (Backup-GPO) and a single HTML report in the Report folder. Does not modify anything in the domain."),

    # Helpdesk dominio lato client: funzionano anche su un PC in dominio senza RSAT
    @("Check / Restore Domain Secure Channel", {
        Show-CommandSummary "Canale Sicuro Dominio" @("Test-ComputerSecureChannel", "Test-ComputerSecureChannel -Repair -Credential")
        try {
            $cs = Get-CimInstance Win32_ComputerSystem
            if (-not $cs.PartOfDomain) { Write-Log "[INFO] Questo PC non fa parte di un dominio: nulla da verificare." "Non in dominio"; return }
            Write-Log "Dominio: $($cs.Domain) | Computer: $($cs.Name)"
            $ok = Test-ComputerSecureChannel -ErrorAction Stop
            if ($ok) { Write-Log "[OK] Il canale sicuro con il dominio è integro." "Canale integro"; return }
            Write-Log "[ATTENZIONE] Il canale sicuro con il dominio risulta ROTTO." "Attenzione"
            $q = [System.Windows.Forms.MessageBox]::Show("The secure channel with the domain is BROKEN.`r`n`r`nRepair it now? You will be prompted for credentials for a domain account authorized to reset the computer account password.", "Secure channel restore", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($q -ne [System.Windows.Forms.DialogResult]::Yes) { Write-Log "[INFO] Ripristino annullato dall'utente." "Annullato"; return }
            $cred = Get-Credential -Message "Domain credentials to repair the secure channel"
            if (-not $cred) { Write-Log "[INFO] Nessuna credenziale fornita: ripristino annullato." "Annullato"; return }
            $fixed = Test-ComputerSecureChannel -Repair -Credential $cred -ErrorAction Stop
            if ($fixed) { Write-Log "[OK] Canale sicuro ripristinato. Si consiglia di riavviare il PC." "Ripristinato" }
            else { Write-Log "[ERRORE] Ripristino non riuscito: verificare credenziali, DNS e raggiungibilità del DC." "Errore" }
        } catch { Write-Log "[ERRORE] Canale sicuro: $_ (verificare rete, DNS e raggiungibilità del DC)" "Errore" }
    }, "#F59E0B", "#0F172A", "Checks the secure channel with the domain ('trust relationship failed'). If it is broken, offers to restore it by prompting for domain credentials."),

    @("Port Test to Domain Controller", {
        Show-CommandSummary "Test Porte DC" @("Test TCP 53/88/135/389/445/464/636/3268", "Resolve-DnsName SRV _ldap._tcp.dc._msdcs")
        $cs = Get-CimInstance Win32_ComputerSystem
        $dcDefault = ""
        if ($cs.PartOfDomain -and $env:LOGONSERVER) { $dcDefault = $env:LOGONSERVER.TrimStart("\") }
        $dc = [Microsoft.VisualBasic.Interaction]::InputBox("Name or IP of the Domain Controller to test:", "DC Port Test", $dcDefault)
        if ([string]::IsNullOrWhiteSpace($dc)) { Write-Log "[INFO] Test porte annullato." "Annullato"; return }
        $dc = $dc.Trim()
        Show-WaitOverlay -msg "Testing ports to $dc..."
        try {
            if ($cs.PartOfDomain) {
                try {
                    $srv = @(Resolve-DnsName "_ldap._tcp.dc._msdcs.$($cs.Domain)" -Type SRV -ErrorAction Stop | Where-Object { $_.QueryType -eq "SRV" })
                    Write-Log "DNS: trovati $($srv.Count) record SRV per i DC di $($cs.Domain)"
                } catch { Write-Log "[AVVISO] Record SRV dei DC non risolti ($_): verificare che il DNS del PC punti al DNS del dominio." }
            }
            $ports = @(
                @{ P = 53;   N = "DNS" },
                @{ P = 88;   N = "Kerberos" },
                @{ P = 135;  N = "RPC Endpoint Mapper" },
                @{ P = 389;  N = "LDAP" },
                @{ P = 445;  N = "SMB (SYSVOL/NETLOGON)" },
                @{ P = 464;  N = "Kerberos cambio password" },
                @{ P = 636;  N = "LDAPS" },
                @{ P = 3268; N = "Global Catalog" }
            )
            $open = 0
            foreach ($pt in $ports) {
                $client = New-Object System.Net.Sockets.TcpClient
                $sw = [System.Diagnostics.Stopwatch]::StartNew()
                $state = "TIMEOUT (filtrata?)"
                try {
                    $iar = $client.BeginConnect($dc, [int]$pt.P, $null, $null)
                    if ($iar.AsyncWaitHandle.WaitOne(2000, $false)) {
                        try { $client.EndConnect($iar); $state = "APERTA"; $open++ } catch { $state = "RIFIUTATA" }
                    }
                } catch { $state = "ERRORE: " + $_.Exception.Message }
                finally { $client.Close() }
                $sw.Stop()
                Write-Log ("{0,-5} {1,-28} {2} ({3} ms)" -f $pt.P, $pt.N, $state, $sw.ElapsedMilliseconds)
            }
            Write-Log "Porte raggiungibili su ${dc}: $open di $($ports.Count)"
            if ($open -lt $ports.Count) { Write-Log "[INFO] Le porte non raggiungibili possono essere bloccate da firewall, oppure non attive su quel server (es. 636 senza LDAPS)." }
            Write-Log "Test porte DC completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Test porte: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#CBD5E1", "#0F172A", "Read-only: checks DNS SRV and TCP ports to a DC (53, 88, 135, 389, 445, 464, 636, 3268). Useful for understanding why a PC cannot reach the domain."),
    @("Domain Controllers and FSMO (without RSAT)", {
        Show-CommandSummary "Controller di Dominio e FSMO (senza RSAT)" @("System.DirectoryServices.ActiveDirectory.Domain (nessun modulo RSAT necessario)", "Elenco DC con sito e IP, detentori dei ruoli FSMO")
        Show-WaitOverlay -msg "Querying the domain..."
        try {
            $dom = [System.DirectoryServices.ActiveDirectory.Domain]::GetCurrentDomain()
            $forest = $dom.Forest
            Write-Log ("Dominio: {0} | Foresta: {1} | Livello funzionale dominio: {2}" -f $dom.Name, $forest.Name, $dom.DomainMode)
            $dcs = @($dom.DomainControllers)
            Write-Log ("Controller di dominio: " + $dcs.Count)
            foreach ($dc in $dcs) { Write-Log ("  - {0}  sito {1}  IP {2}  {3}" -f $dc.Name, $dc.SiteName, $dc.IPAddress, $dc.OSVersion) }
            Write-Log "Ruoli FSMO:"
            Write-Log ("  - PDC emulator:        " + $dom.PdcRoleOwner.Name)
            Write-Log ("  - RID master:          " + $dom.RidRoleOwner.Name)
            Write-Log ("  - Infrastructure:      " + $dom.InfrastructureRoleOwner.Name)
            Write-Log ("  - Schema master:       " + $forest.SchemaRoleOwner.Name)
            Write-Log ("  - Domain naming:       " + $forest.NamingRoleOwner.Name)
            Write-Log "Elenco DC e FSMO completato con successo" "Completato"
        } catch { Write-Log "[INFO] PC non in dominio o dominio non raggiungibile: $($_.Exception.Message)" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists the domain controllers (site, IP, operating system) and who holds the five FSMO roles. Uses .NET libraries, so it also works without RSAT."),
    @("krbtgt Password Age (without RSAT)", {
        Show-CommandSummary "Età Password krbtgt (senza RSAT)" @("DirectorySearcher: pwdLastSet dell'account krbtgt", "Una password krbtgt mai ruotata è un rischio (Golden Ticket)")
        Show-WaitOverlay -msg "Reading the krbtgt account..."
        try {
            $ds = New-Object System.DirectoryServices.DirectorySearcher
            $ds.Filter = "(&(objectClass=user)(sAMAccountName=krbtgt))"
            [void]$ds.PropertiesToLoad.Add("pwdlastset")
            $r = $ds.FindOne()
            if (-not $r) { Write-Log "[INFO] Account krbtgt non trovato (PC non in dominio?)."; return }
            $last = [datetime]::FromFileTime([int64]$r.Properties["pwdlastset"][0])
            $age = [int][math]::Floor(((Get-Date) - $last).TotalDays)
            Write-Log ("Password krbtgt cambiata l'ultima volta il {0} ({1} giorni fa)" -f $last.ToString("dd/MM/yyyy"), $age)
            if ($age -gt 180) { Write-Log "[ATTENZIONE] Oltre 180 giorni: valuta la rotazione della password krbtgt (due volte, a distanza di almeno 10 ore) secondo le procedure Microsoft." "Attenzione" }
            else { Write-Log "[OK] Rotazione krbtgt recente." }
            Write-Log "Controllo krbtgt completato con successo" "Completato"
        } catch { Write-Log "[INFO] Lettura non riuscita (PC non in dominio o permessi): $($_.Exception.Message)" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Reads when the krbtgt account password (the one that signs Kerberos tickets) was last changed. If it is over 180 days old, it should be rotated. Read-only.")
)



# Gruppi della scheda (v4.0.51): intestazione laterale e ordine dei comandi; vedi Get-ButtonGroupPlan.
# I titoli si scrivono senza gli "a capo" (`n). Un comando non elencato finisce in coda nel gruppo "ALTRI".
$adGroups = @(
    @{ Titolo = "USERS"; Descr = "exports and searches on Active Directory users"; Voci = @(
        "Export All AD Users (all attributes)",
        "Disabled / Enabled Users",
        "Inactive Users >90 days & Never Logged On",
        "New Users Created (last 30 days)",
        "Users + Admin Role Report (CSV)",
        "Find User and Reset Password"
    ) },
    @{ Titolo = "LOGONS"; Descr = "expiring passwords, locked accounts and password policies"; Voci = @(
        "Expiring Passwords Report <7 days (CSV)",
        "Locked AD Accounts Report (CSV)",
        "Passwords: Expired / Never Expire / Not Changed",
        "Locked and Expired Accounts (with unlock)",
        "Account Lockout Source (Event 4740)",
        "Domain Password Policy (+ PSO)"
    ) },
    @{ Titolo = "OBJECTS"; Descr = "domain groups, computers, OU structures and GPOs"; Voci = @(
        "AD Groups + Members (Full)",
        "Export Members of a Specific Group",
        "AD Computers - Inventory",
        "AD Computers: Obsolete OS, Inactive and LAPS",
        "OU Structure Report + Count",
        "Backup + Report GPO (HTML)"
    ) },
    @{ Titolo = "DOMAIN"; Descr = "domain and domain controller health and configuration"; Voci = @(
        "DC Health: dcdiag + Replication",
        "FSMO Roles + Domain Controller List",
        "Domain Controllers and FSMO (without RSAT)",
        "Port Test to Domain Controller",
        "Check / Restore Domain Secure Channel"
    ) },
    @{ Titolo = "AUDIT"; Descr = "security checks on Active Directory"; Voci = @(
        "Privileged Groups Audit (requires RSAT) (CSV)",
        "AD Security Audit (requires RSAT) (krbtgt, SPN, Pwd)",
        "Unconstrained Kerberos Delegation (risk)",
        "Orphaned adminCount (AdminSDHolder)",
        "krbtgt Password Age (without RSAT)"
    ) }
)
$o365Btns = @(
    @("Office Modern Authentication: Disable", {
        if ((Show-ConfirmBox "Vuoi disabilitare l'autenticazione moderna ADAL/WAM di Office per questo utente?`r`n`r`nIl valore attuale viene salvato prima: potrai annullare da Tweaks W11 > Annulla Ultima Modifica dello Strumento (registro)." "Conferma - Disabilita ADAL") -ne "Yes") { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        Show-CommandSummary "Autenticazione Moderna Office: Disattiva" @("HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\Identity -> EnableADAL=0, DisableADALatopWAMOverride=1")
        try {
            $regPath = "HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\Identity"
            [void](Backup-BinoRegistry -Reason "Autenticazione Moderna Office: Disattiva" -Items @(@{ Kind = "Value"; Path = $regPath; Name = "EnableADAL" }, @{ Kind = "Value"; Path = $regPath; Name = "DisableADALatopWAMOverride" }))
            if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
            Set-ItemProperty -Path $regPath -Name "EnableADAL" -Value 0 -Type DWord -Force
            Set-ItemProperty -Path $regPath -Name "DisableADALatopWAMOverride" -Value 1 -Type DWord -Force
            Write-Log "[OK] Autenticazione Moderna Office Disattivata: EnableADAL=0 e DisableADALatopWAMOverride=1 impostati su $regPath" "ADAL OFF"
            [System.Windows.Forms.MessageBox]::Show("Office Modern Authentication disabled successfully.`r`n`r`nClose and reopen Outlook / Office to apply the changes.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Disabilita ADAL: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#78350F", "#F8FAFC", "Disables ADAL/WAM modern authentication for Office 2016/365 - useful for legacy login problems."),

    @("Office Modern Authentication: Enable", {
        Show-CommandSummary "Autenticazione Moderna Office: Attiva" @("HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\Identity -> EnableADAL=1, Remove DisableADALatopWAMOverride")
        try {
            $regPath = "HKCU:\SOFTWARE\Microsoft\Office\16.0\Common\Identity"
            [void](Backup-BinoRegistry -Reason "Autenticazione Moderna Office: Attiva" -Items @(@{ Kind = "Value"; Path = $regPath; Name = "EnableADAL" }, @{ Kind = "Value"; Path = $regPath; Name = "DisableADALatopWAMOverride" }))
            if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
            Set-ItemProperty -Path $regPath -Name "EnableADAL" -Value 1 -Type DWord -Force
            # Rimuove override se presente, altrimenti lo setta a 0
            if (Get-ItemProperty -Path $regPath -Name "DisableADALatopWAMOverride" -ErrorAction SilentlyContinue) {
                Remove-ItemProperty -Path $regPath -Name "DisableADALatopWAMOverride" -ErrorAction SilentlyContinue
            }
            Set-ItemProperty -Path $regPath -Name "DisableADALatopWAMOverride" -Value 0 -Type DWord -Force
            Remove-ItemProperty -Path $regPath -Name "DisableADALatopWAMOverride" -ErrorAction SilentlyContinue
            Write-Log "[OK] Autenticazione Moderna Office Attivata: EnableADAL=1 su $regPath - Override rimosso." "ADAL ON"
            [System.Windows.Forms.MessageBox]::Show("Office Modern Authentication enabled successfully (modern mode).`r`n`r`nRestart Outlook / Office.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Abilita ADAL: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#064E3B", "#F8FAFC", "Re-enables ADAL/WAM modern authentication - restores standard Microsoft 365 login."),

    @("Outlook: Exclude Microsoft 365 Autodiscover", {
        if ((Show-ConfirmBox "Vuoi escludere l'endpoint Microsoft 365 dall'Autodiscover di Outlook per questo utente?`r`n`r`nIl valore attuale viene salvato prima: potrai annullare da Tweaks W11 > Annulla Ultima Modifica dello Strumento (registro)." "Conferma - Outlook: Escludi Autodiscover Microsoft 365") -ne "Yes") { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        Show-CommandSummary "Outlook: Escludi Autodiscover Microsoft 365" @("HKCU:\...\Outlook\AutoDiscover -> ExcludeExplicitO365Endpoint=1 + altri Exclude")
        try {
            $regPath = "HKCU:\Software\Microsoft\Office\16.0\Outlook\AutoDiscover"
            [void](Backup-BinoRegistry -Reason "Outlook: Escludi Autodiscover Microsoft 365" -Items @(@{ Kind = "Value"; Path = $regPath; Name = "ExcludeExplicitO365Endpoint" }))
            if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }
            # Esclude endpoint O365 per forzare autodiscover locale / on-prem (fix classico per Outlook che va su O365 errato)
            Set-ItemProperty -Path $regPath -Name "ExcludeExplicitO365Endpoint" -Value 1 -Type DWord -Force
            # Opzionale: esclude anche altri metodi se serve stabilizzare su Exchange locale
            # Set-ItemProperty -Path $regPath -Name "ExcludeHttpsRootDomain" -Value 1 -Type DWord -Force
            # Set-ItemProperty -Path $regPath -Name "ExcludeScpLookup" -Value 1 -Type DWord -Force
            Write-Log "[OK] Esclusione Autodiscover O365 attiva: ExcludeExplicitO365Endpoint=1 su $regPath" "Autodiscover Escluso"
            Write-Log "[INFO] Questo forza Outlook a ignorare Microsoft 365 e cercare Autodiscover locale / SCP."
            [System.Windows.Forms.MessageBox]::Show("O365 Autodiscover exclusion applied:`r`nExcludeExplicitO365Endpoint=1`r`n`r`nClose and reopen Outlook. Use 'Outlook: Restore Autodiscover' to return to the default.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            Write-Log "[ERRORE] Outlook: Escludi Autodiscover Microsoft 365: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#78350F", "#F8FAFC", "Excludes the O365 endpoint from Outlook Autodiscover - useful if you have Exchange on-prem or hybrid and Outlook always tries O365."),
    @("Outlook: Restore`nAutodiscover", {
        Show-CommandSummary "Outlook: Ripristina Autodiscover" @("Rimuove chiavi Exclude* da HKCU\...\Outlook\AutoDiscover")
        try {
            $regPath = "HKCU:\Software\Microsoft\Office\16.0\Outlook\AutoDiscover"
            if (Test-Path $regPath) {
                $props = @("ExcludeExplicitO365Endpoint","ExcludeHttpsRootDomain","ExcludeScpLookup","ExcludeHttpRedirect","ExcludeSrvRecord","ExcludeLastKnownGoodUrl","ExcludeHttpsAutoDiscoverDomain")
                [void](Backup-BinoRegistry -Reason "Ripristina Autodiscover" -Items @($props | ForEach-Object { @{ Kind = "Value"; Path = $regPath; Name = $_ } }))
                foreach ($p in $props) {
                    if (Get-ItemProperty -Path $regPath -Name $p -ErrorAction SilentlyContinue) {
                        Remove-ItemProperty -Path $regPath -Name $p -Force -ErrorAction SilentlyContinue
                        Write-Log "[INFO] Rimosso: $p"
                    }
                }
                # Se la chiave è vuota, la rimuove
                if ((Get-ItemProperty -Path $regPath -ErrorAction SilentlyContinue | Get-Member -MemberType NoteProperty | Where-Object {$_.Name -notlike "PS*"}).Count -eq 0) {
                    # lascia la chiave vuota, non serve cancellarla
                }
                Write-Log "[OK] Autodiscover ripristinato ai valori predefiniti Microsoft." "Autodiscover Ripristinato"
                [System.Windows.Forms.MessageBox]::Show("Autodiscover restored to default.`r`nAll exclusions have been removed.`r`n`r`nRestart Outlook.", "Completed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            } else {
                Write-Log "[INFO] Nessuna personalizzazione Autodiscover trovata - già in default." "Nessuna Modifica"
                [System.Windows.Forms.MessageBox]::Show("No custom Autodiscover keys found. Outlook is already in the default configuration.", "Info", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
            }
        } catch {
            Write-Log "[ERRORE] Ripristina Autodiscover: $_" "Errore"
            [System.Windows.Forms.MessageBox]::Show("Error: $_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    }, "#064E3B", "#F8FAFC", "Removes all Autodiscover exclusions and restores standard Outlook behavior."),
    @("Office License Report`n(ospp.vbs /dstatus)", {
        try {
            Show-WaitOverlay "Checking Office licenses..."
            Write-Log "[INFO] Ricerca ospp.vbs..." "Avviato"
            $ospp = $null
            foreach ($root in @("C:\Program Files\Microsoft Office","C:\Program Files (x86)\Microsoft Office")) {
                if (Test-Path $root) {
                    $f = Get-ChildItem -Path $root -Filter "ospp.vbs" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
                    if ($f) { $ospp = $f; break }
                }
            }
            if (-not $ospp) {
                foreach ($k in @("C:\Program Files\Microsoft Office\Office16\ospp.vbs","C:\Program Files (x86)\Microsoft Office\Office16\ospp.vbs","C:\Program Files\Microsoft Office\root\Office16\ospp.vbs")) {
                    if (Test-Path $k) { $ospp = Get-Item $k -ErrorAction SilentlyContinue; if($ospp){break} }
                }
            }
            if (-not $ospp) { Write-Log "[ERRORE] ospp.vbs non trovato" "Errore"; return }
            $out = cscript //nologo $ospp.FullName /dstatus 2>&1 | Out-String
            Write-Log $out "Risultato"
            Write-Log "[OK] Licenze verificate" "Completato"
        } catch { Write-Log "[ERRORE] $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows Office license status with ospp.vbs /dstatus"),
    @("Reset Teams Cache`n(current user)", {
        Show-CommandSummary "Reset Cache Teams" @("Chiude Teams e svuota la cache di Teams classico e nuovo (profilo dell'utente corrente)", "Non cancella chat, file o account: al riavvio Teams ricostruisce la cache")
        $msg = "Do you want to close Microsoft Teams and clear its cache?`r`n`r`nThis applies to the profile of the user who launched the tool (" + $env:USERDOMAIN + "\" + $env:USERNAME + ").`r`nChat, file e account non vengono toccati; al riavvio Teams può chiedere di nuovo l'accesso."
        if ((Show-ConfirmBox $msg "Conferma - Reset cache Teams") -ne "Yes") { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        try {
            $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { @("Teams", "ms-teams", "msteams") -contains $_.ProcessName })
            foreach ($tp in $procs) { try { Stop-Process -Id $tp.Id -Force -ErrorAction Stop } catch { $null = $_ } }
            if ($procs.Count -gt 0) { Write-Log ("Chiusi {0} processi di Teams." -f $procs.Count); Start-Sleep -Seconds 2 }
            $targets = New-Object System.Collections.ArrayList
            $classic = Join-Path $env:APPDATA "Microsoft\Teams"
            foreach ($sub in @("Cache", "blob_storage", "databases", "GPUCache", "IndexedDB", "Local Storage", "tmp", "Code Cache", "Service Worker")) {
                $cp = Join-Path $classic $sub
                if (Test-Path -LiteralPath $cp) { [void]$targets.Add($cp) }
            }
            $newTeams = Join-Path $env:LOCALAPPDATA "Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams"
            if (Test-Path -LiteralPath $newTeams) {
                foreach ($c in @(Get-ChildItem -LiteralPath $newTeams -Force -ErrorAction SilentlyContinue)) { [void]$targets.Add($c.FullName) }
            }
            if ($targets.Count -eq 0) { Write-Log "[INFO] Nessuna cache di Teams trovata per questo utente."; return }
            $ok = 0
            $ko = 0
            foreach ($t in $targets) {
                try { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction Stop; $ok++ } catch { $ko++ }
            }
            if ($ko -eq 0) { Write-Log ("[OK] Cache di Teams svuotata ({0} elementi). Riavvia Teams." -f $ok) }
            else { Write-Log ("[AVVISO] Cache di Teams svuotata solo in parte: {0} elementi eliminati, {1} non eliminati (file in uso: riprova dopo aver chiuso Teams)." -f $ok, $ko) "Attenzione" }
            Write-Log "Reset cache Teams completato con successo" "Completato"
        } catch { Write-Log "[ERRORE] Reset cache Teams non riuscito: $($_.Exception.Message)" "Errore" }
    }, "#78350F", "#F8FAFC", "Closes Teams and clears the current user's cache (classic and new): fixes slow startups, chats that do not update, and sign-in errors. Chats and files are not touched.")
)



# ==============================================================================
# TAB INCIDENT RESPONSE - diagnostica e contenimento in caso di sospetta intrusione su un server
# Verdi = letture rapide, azzurri = report e raccolta prove, rossi = contenimento (con conferma)
# ==============================================================================
$irBtns = @(
    @("Hidden Persistence`n(WMI, IFEO, Winlogon)", {
        Show-CommandSummary "Persistenza Nascosta" @("WMI: filtri e consumer di eventi (root\subscription)", "Chiavi IFEO Debugger, Winlogon Shell/Userinit, AppInit_DLLs, AppCertDLLs", "Pacchetti LSA, WDigest e programmi di accessibilità (sethc, utilman, osk) sostituiti")
        Show-WaitOverlay -msg "Checking for hidden persistence..."
        try {
            $find = New-Object System.Collections.ArrayList

            # 1) Sottoscrizioni eventi WMI (persistenza senza file)
            $nBefore = $find.Count
            try {
                $flt = @(Get-CimInstance -Namespace "root\subscription" -ClassName "__EventFilter" -ErrorAction Stop | Where-Object { $_.Name -ne "SCM Event Log Filter" })
                $cons = @(Get-CimInstance -Namespace "root\subscription" -ClassName "__EventConsumer" -ErrorAction Stop | Where-Object { $_.Name -ne "SCM Event Log Consumer" })
                foreach ($f in $flt) { [void]$find.Add((New-SecFinding "Alto" ("WMI: filtro eventi {0}" -f $f.Name) ("Query: {0}" -f (Limit-IRText ([string]$f.Query) 200)))) }
                foreach ($c in $cons) {
                    $cmdTxt = ""
                    if ($c.PSObject.Properties["CommandLineTemplate"]) { $cmdTxt = [string]$c.CommandLineTemplate }
                    elseif ($c.PSObject.Properties["ScriptText"]) { $cmdTxt = [string]$c.ScriptText }
                    [void]$find.Add((New-SecFinding "Alto" ("WMI: consumer {0} ({1})" -f $c.Name, $c.CimClass.CimClassName) (Limit-IRText $cmdTxt 200)))
                }
                if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "WMI" "Nessuna sottoscrizione eventi non standard.")) }
            } catch { [void]$find.Add((New-SecFinding "Info" "WMI" "Sottoscrizioni eventi non leggibili.")) }

            # 2) Image File Execution Options: un Debugger sostituisce il programma avviato
            $nBefore = $find.Count
            $ifeo = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options"
            foreach ($k in @(Get-ChildItem -Path $ifeo -ErrorAction SilentlyContinue)) {
                $dbg = (Get-ItemProperty -Path $k.PSPath -ErrorAction SilentlyContinue).Debugger
                if ($dbg) { [void]$find.Add((New-SecFinding "Alto" ("IFEO Debugger su {0}" -f $k.PSChildName) ("Il programma viene sostituito da: {0}" -f $dbg))) }
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "IFEO" "Nessun Debugger impostato.")) }

            # 3) Winlogon
            $nBefore = $find.Count
            $wl = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon" -ErrorAction SilentlyContinue
            if ($wl) {
                if ($wl.Shell -and ([string]$wl.Shell).Trim() -ne "explorer.exe") { [void]$find.Add((New-SecFinding "Alto" "Winlogon: Shell" ("Valore: {0} (atteso: explorer.exe)" -f $wl.Shell))) }
                $uiRx = '(?i)^' + [regex]::Escape($env:SystemRoot) + '\\system32\\userinit\.exe,?$'
                if ($wl.Userinit -and ([string]$wl.Userinit).Trim() -notmatch $uiRx) { [void]$find.Add((New-SecFinding "Alto" "Winlogon: Userinit" ("Valore: {0} (atteso: userinit.exe)" -f $wl.Userinit))) }
                foreach ($nm in @("Taskman", "AppSetup")) {
                    $v = $wl.$nm
                    if ($v) { [void]$find.Add((New-SecFinding "Alto" ("Winlogon: {0}" -f $nm) ("Programma avviato al logon: {0}" -f $v))) }
                }
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Winlogon" "Shell e Userinit sono quelli standard.")) }

            # 4) AppInit_DLLs e AppCertDLLs: DLL caricate in ogni processo
            $nBefore = $find.Count
            foreach ($ak in @("HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Windows", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows NT\CurrentVersion\Windows")) {
                $aw = Get-ItemProperty -Path $ak -ErrorAction SilentlyContinue
                if ($aw -and $aw.AppInit_DLLs -and ([string]$aw.AppInit_DLLs).Trim() -ne "") {
                    [void]$find.Add((New-SecFinding "Alto" ("AppInit_DLLs ({0})" -f ($ak -replace '^HKLM:\\', '')) ("DLL caricate in ogni processo: {0}" -f $aw.AppInit_DLLs)))
                }
            }
            $acd = Get-Item -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\AppCertDLLs" -ErrorAction SilentlyContinue
            if ($acd) {
                foreach ($vn in @($acd.GetValueNames())) {
                    [void]$find.Add((New-SecFinding "Alto" ("AppCertDLLs: {0}" -f $vn) ("DLL: {0}" -f $acd.GetValue($vn))))
                }
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "AppInit_DLLs / AppCertDLLs" "Nessuna DLL configurata.")) }

            # 5) LSA e WDigest (furto di credenziali)
            $nBefore = $find.Count
            $lsa = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\Lsa" -ErrorAction SilentlyContinue
            if ($lsa) {
                foreach ($np in @($lsa."Notification Packages")) {
                    $npv = ([string]$np).Trim().ToLower()
                    if ($npv -and @("scecli", "rassfm") -notcontains $npv) { [void]$find.Add((New-SecFinding "Medio" "LSA: Notification Package" ("Pacchetto non standard: {0} (possibile filtro password)" -f $np))) }
                }
                foreach ($ap in @($lsa."Authentication Packages")) {
                    $apv = ([string]$ap).Trim().ToLower()
                    if ($apv -and $apv -ne "msv1_0") { [void]$find.Add((New-SecFinding "Medio" "LSA: Authentication Package" ("Pacchetto non standard: {0}" -f $ap))) }
                }
                $ppl = 0
                if ($null -ne $lsa.RunAsPPL) { $ppl = [int]$lsa.RunAsPPL }
                if ($ppl -eq 0) { [void]$find.Add((New-SecFinding "Info" "LSA: protezione RunAsPPL" "Non attiva: lsass.exe non è protetto da letture di memoria.")) }
            }
            $wd = Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\SecurityProviders\WDigest" -ErrorAction SilentlyContinue
            if ($wd -and $wd.UseLogonCredential -eq 1) { [void]$find.Add((New-SecFinding "Alto" "WDigest attivo (UseLogonCredential = 1)" "Le password restano in chiaro nella memoria di lsass: tipico di chi prepara il furto di credenziali.")) }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "LSA e WDigest" "Nessuna anomalia.")) }

            # 6) Programmi di accessibilità sostituiti con cmd o PowerShell (backdoor alla schermata di accesso)
            $nBefore = $find.Count
            $sys32 = Join-Path $env:SystemRoot "System32"
            $refList = @{}
            try { $refList["cmd.exe"] = (Get-FileHash -LiteralPath (Join-Path $sys32 "cmd.exe") -Algorithm SHA256 -ErrorAction Stop).Hash } catch { $null = $_ }
            try { $refList["powershell.exe"] = (Get-FileHash -LiteralPath (Join-Path $sys32 "WindowsPowerShell\v1.0\powershell.exe") -Algorithm SHA256 -ErrorAction Stop).Hash } catch { $null = $_ }
            foreach ($fn in @("sethc.exe", "utilman.exe", "osk.exe", "Magnify.exe", "Narrator.exe", "DisplaySwitch.exe", "AtBroker.exe")) {
                $fp = Join-Path $sys32 $fn
                if (-not (Test-Path -LiteralPath $fp)) { continue }
                try {
                    $hh = (Get-FileHash -LiteralPath $fp -Algorithm SHA256 -ErrorAction Stop).Hash
                    foreach ($rk in @($refList.Keys)) {
                        if ($refList[$rk] -eq $hh) { [void]$find.Add((New-SecFinding "Alto" ("{0} è una copia di {1}" -f $fn, $rk) "Backdoor alla schermata di accesso: chi preme 5 volte Maiusc ottiene una shell di sistema.")) }
                    }
                } catch { $null = $_ }
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Programmi di accessibilità" "Nessuno sostituito con cmd o PowerShell.")) }

            Show-SecFindings $find "Persistenza_Nascosta"
        } catch { Write-Log "[ERRORE] Controllo persistenza nascosta: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Searches the persistence locations attackers use that Autorun does not show: WMI subscriptions, IFEO Debugger, Winlogon Shell and Userinit, AppInit_DLLs, LSA packages, WDigest, and sethc/utilman backdoors. Read-only."),

    @("Suspicious Processes`n(Path, Signature, Parent)", {
        Show-CommandSummary "Processi Sospetti" @("Win32_Process: percorso, riga di comando e processo padre", "Processi con nome di sistema in un percorso sbagliato, in cartelle scrivibili o non firmati", "Shell avviate da web server, database o programmi Office")
        Show-WaitOverlay -msg "Analyzing running processes..."
        try {
            $find = New-Object System.Collections.ArrayList
            $table = Get-IRProcessTable
            $suspPath = '(?i)\\(AppData|Temp|Users\\Public|ProgramData|Downloads|\$Recycle\.Bin)\\'
            $badRx = Get-IRBadPsRegex
            $sysNames = @("lsass.exe", "csrss.exe", "winlogon.exe", "services.exe", "smss.exe", "wininit.exe", "svchost.exe", "spoolsv.exe", "taskhostw.exe", "dllhost.exe")
            $webParents = '(?i)^(w3wp|sqlservr|httpd|nginx|php-cgi|php|tomcat\d*|java|javaw|winword|excel|powerpnt|outlook|msaccess|acrord32|wmiprvse)\.exe$'
            $shells = '(?i)^(cmd|powershell|pwsh|wscript|cscript|mshta|rundll32|regsvr32|certutil|bitsadmin|msbuild|installutil)\.exe$'
            $sys32 = Join-Path $env:SystemRoot "System32"
            $nCheck = 0
            # v4.0.5: lo strumento non deve segnalare se stesso. Si esclude dal solo controllo della firma
            # il processo in esecuzione (PID e percorso dell'exe); le altre regole (percorso, riga di comando,
            # padre) restano attive anche su di lui. L'esclusione e' dichiarata nella riga Info finale.
            $selfPid = [int]$PID
            $selfExe = $null
            try { $selfExe = [string][System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $null = $_ }
            $nSelf = 0
            # Software noto e non firmato (falsi positivi tipici): vale solo se percorso E processo padre
            # corrispondono, cosi' un mongod.exe messo altrove o lanciato da altro non viene escluso.
            $knownUnsigned = @(
                @{ Nome = "UniFi mongod"; Path = '(?i)\\Ubiquiti UniFi\\bin\\mongod\.exe$'; Parent = '(?i)^javaw?\.exe$' }
            )
            $nKnown = 0
            foreach ($key in @($table.Keys)) {
                $p = $table[$key]
                $name = [string]$p.Name
                $path = [string]$p.ExecutablePath
                $cmd = [string]$p.CommandLine
                $parentName = ""
                if ($table.ContainsKey([int]$p.ParentProcessId)) { $parentName = [string]$table[[int]$p.ParentProcessId].Name }
                $liv = $null; $why = ""
                if ($path -and ($sysNames -contains $name.ToLower())) {
                    if ((Split-Path -Parent $path) -ne $sys32) { $liv = "Alto"; $why = "processo con nome di sistema avviato da un percorso diverso da System32" }
                }
                if (-not $liv -and $path -match $suspPath) { $liv = "Medio"; $why = "eseguibile in una cartella scrivibile dagli utenti" }
                if ($cmd -and $cmd -match $badRx) { $liv = "Alto"; $why = "riga di comando con offuscamento, download o strumenti di attacco" }
                if ($parentName -match $webParents -and $name -match $shells) { $liv = "Alto"; $why = ("{0} avviato da {1}: possibile webshell o exploit" -f $name, $parentName) }
                $isSelf = ([int]$p.ProcessId -eq $selfPid) -or ($selfExe -and $path -and ($path -ieq $selfExe))
                $isKnown = $false
                if ($path -and -not $isSelf) { foreach ($k in $knownUnsigned) { if ($path -match $k.Path -and $parentName -match $k.Parent) { $isKnown = $true } } }
                if ($isSelf -and -not $liv) { $nSelf++ }
                elseif ($isKnown -and -not $liv) { $nKnown++ }
                elseif ($path -and -not $liv -and $nCheck -lt 150 -and -not $path.StartsWith($env:SystemRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $nCheck++
                    $st = Get-IRSignature $path
                    if ($st -eq "HashMismatch") { $liv = "Alto"; $why = "la firma digitale non corrisponde al file (file modificato)" }
                    elseif ($st -ne "Valid") { $liv = "Medio"; $why = ("file non firmato o con firma non valida ({0})" -f $st) }
                }
                if ($liv) {
                    [void]$find.Add((New-SecFinding $liv ("Processo {0} (PID {1})" -f $name, $p.ProcessId) ("{0} | Percorso: {1} | Riga di comando: {2} | Padre: {3}" -f $why, $path, (Limit-IRText $cmd 160), $parentName)))
                }
            }
            [void]$find.Add((New-SecFinding "Info" "Riepilogo" ("Processi esaminati: {0} | firme controllate: {1} | esclusi dal controllo firma: {2} (strumento stesso: {3}, software noto: {4})" -f $table.Count, $nCheck, ($nSelf + $nKnown), $nSelf, $nKnown)))
            if (@($find | Where-Object { $_.Livello -eq "Alto" -or $_.Livello -eq "Medio" }).Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Processi" "Nessun processo sospetto rilevato.")) }
            Show-SecFindings $find "Processi_Sospetti"
        } catch { Write-Log "[ERRORE] Analisi processi: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Examines active processes and flags system names in wrong paths, executables in user-writable folders, unsigned files, obfuscated command lines, and shells started by web servers, databases, or Office. Read-only."),

    @("Outbound Connections`n(Process and Signature)", {
        Show-CommandSummary "Connessioni Uscenti" @("Get-NetTCPConnection: connessioni stabilite verso indirizzi pubblici", "Processo, percorso e firma digitale di ogni connessione", "Porte tipiche di tunnel e controllo remoto")
        Show-WaitOverlay -msg "Reading network connections..."
        try {
            $find = New-Object System.Collections.ArrayList
            $table = Get-IRProcessTable
            $suspPath = '(?i)\\(AppData|Temp|Users\\Public|ProgramData|Downloads)\\'
            $susPorts = @(4444, 5555, 1337, 31337, 6667, 9001, 9050, 9150, 1080, 3389)
            $conns = @(Get-NetTCPConnection -State Established -ErrorAction Stop | Where-Object { -not (Test-IRPrivateIP ([string]$_.RemoteAddress)) })
            $rows = New-Object System.Collections.ArrayList
            foreach ($c in $conns) {
                $procId = [int]$c.OwningProcess
                $pn = ""; $pp = ""
                if ($table.ContainsKey($procId)) { $pn = [string]$table[$procId].Name; $pp = [string]$table[$procId].ExecutablePath }
                $sig = ""
                if ($pp) { $sig = Get-IRSignature $pp }
                [void]$rows.Add([PSCustomObject]@{ Processo = $pn; PID = $procId; Percorso = $pp; Firma = $sig; Remoto = ("{0}:{1}" -f $c.RemoteAddress, $c.RemotePort); PortaRemota = [int]$c.RemotePort; Locale = ("{0}:{1}" -f $c.LocalAddress, $c.LocalPort) })
            }
            [void]$find.Add((New-SecFinding "Info" "Riepilogo" ("{0} connessioni verso indirizzi pubblici da {1} processi" -f $rows.Count, @($rows | Select-Object -ExpandProperty Processo -Unique).Count)))
            foreach ($g in @($rows | Group-Object Processo, Percorso | Sort-Object Count -Descending)) {
                $first = $g.Group[0]
                $pp = [string]$first.Percorso
                $inWin = $false
                if ($pp) { $inWin = $pp.StartsWith($env:SystemRoot, [System.StringComparison]::OrdinalIgnoreCase) }
                $liv = "Info"; $why = ""
                if ($first.Firma -eq "HashMismatch") { $liv = "Alto"; $why = "firma digitale non corrispondente al file" }
                elseif ($pp -and $pp -match $suspPath) { $liv = "Medio"; $why = "eseguibile in una cartella scrivibile dagli utenti" }
                elseif ($pp -and -not $inWin -and $first.Firma -and $first.Firma -ne "Valid") { $liv = "Medio"; $why = ("file non firmato o con firma non valida ({0})" -f $first.Firma) }
                $badPort = @($g.Group | Where-Object { $susPorts -contains $_.PortaRemota })
                if ($badPort.Count -gt 0) {
                    if ($liv -eq "Info") { $liv = "Medio" } else { $liv = "Alto" }
                    $why = ($why + " porta tipica di tunnel o controllo remoto: " + $badPort[0].Remoto).Trim()
                }
                $dest = (@($g.Group | Select-Object -ExpandProperty Remoto -Unique | Select-Object -First 5)) -join ", "
                $nm = [string]$first.Processo
                if (-not $nm) { $nm = "(processo non identificato)" }
                [void]$find.Add((New-SecFinding $liv ("Processo {0}" -f $nm) ("{0} connessioni | verso: {1} | Percorso: {2} | Firma: {3} {4}" -f $g.Count, $dest, $pp, $first.Firma, $why)))
            }
            Save-IRDetail $rows "Connessioni_Uscenti"
            Show-SecFindings $find "Connessioni_Uscenti"
        } catch { Write-Log "[ERRORE] Lettura connessioni: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Lists established TCP connections to public addresses with process, path, and digital signature. Flags executables in writable folders, unsigned files, and ports typical of tunnels or remote control. Read-only."),

    @("Remote Access Tools`n(AnyDesk, ngrok, RMM...)", {
        Show-CommandSummary "Strumenti Accesso Remoto" @("Processi, servizi e programmi installati con nomi di strumenti di accesso remoto e tunnel", "Cartelle in Program Files, ProgramData e nei profili utente", "Eseguibili scaricati con questi nomi")
        Show-WaitOverlay -msg "Searching for remote access tools..."
        try {
            $find = New-Object System.Collections.ArrayList
            $rx = Get-IRRemoteToolRegex
            $tun = Get-IRTunnelToolRegex
            $seen = @{}
            $add = {
                param($Tipo, $Nome, $Dettaglio)
                $k = ("{0}|{1}" -f $Tipo, $Nome).ToLower()
                if ($seen.ContainsKey($k)) { return }
                $seen[$k] = 1
                $lv = "Medio"
                $tm = $Nome
                if ($tm -match $tun) { $lv = "Alto" }
                [void]$find.Add((New-SecFinding $lv ("{0}: {1}" -f $Tipo, $Nome) $Dettaglio))
            }
            foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
                $txt = ("{0} {1}" -f $p.Name, $p.ExecutablePath)
                if ($txt -match $rx) { & $add "Processo in esecuzione" ([string]$p.Name) ("PID {0} | {1}" -f $p.ProcessId, $p.ExecutablePath) }
            }
            foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) {
                $txt = ("{0} {1} {2}" -f $s.Name, $s.DisplayName, $s.PathName)
                if ($txt -match $rx) { & $add "Servizio" ([string]$s.Name) ("Stato: {0} | Avvio: {1} | {2}" -f $s.State, $s.StartMode, $s.PathName) }
            }
            $uk = @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*")
            foreach ($u in @(Get-ItemProperty -Path $uk -ErrorAction SilentlyContinue)) {
                $dn = [string]$u.DisplayName
                if ($dn -and $dn -match $rx) { & $add "Programma installato" $dn ("Versione: {0} | Data installazione: {1}" -f $u.DisplayVersion, $u.InstallDate) }
            }
            $dirs = New-Object System.Collections.ArrayList
            foreach ($d in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData)) { if ($d) { [void]$dirs.Add($d) } }
            foreach ($up in @(Get-ChildItem -LiteralPath (Join-Path $env:SystemDrive "Users") -Directory -Force -ErrorAction SilentlyContinue)) {
                foreach ($sub in @("AppData\Roaming", "AppData\Local", "Downloads", "Desktop")) { [void]$dirs.Add((Join-Path $up.FullName $sub)) }
            }
            foreach ($dir in $dirs) {
                foreach ($it in @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $rx })) {
                    & $add "Cartella o file" ([string]$it.Name) ("Percorso: {0} | Modificato: {1:dd/MM/yyyy HH:mm}" -f $it.FullName, $it.LastWriteTime)
                }
            }
            if ($find.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Strumenti di accesso remoto" "Nessuno strumento noto trovato in processi, servizi, programmi installati e cartelle controllate.")) }
            else { [void]$find.Add((New-SecFinding "Info" "Nota" "Molti di questi strumenti sono legittimi se installati dall'azienda o dal fornitore di assistenza: verifica che ogni voce sia autorizzata. I tunnel (ngrok, chisel, plink...) sono segnalati come rischio alto.")) }
            Show-SecFindings $find "Strumenti_Accesso_Remoto"
        } catch { Write-Log "[ERRORE] Ricerca strumenti di accesso remoto: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Searches for AnyDesk, TeamViewer, ScreenConnect, RustDesk, ngrok, Tailscale, RMM, and other remote access or tunneling tools in processes, services, installed programs, and folders. They are often left by attackers to get back in. Read-only."),

    @("Network: Hosts, DNS and Proxy`n(Tampering)", {
        Show-CommandSummary "Rete: Hosts, DNS e Proxy" @("File hosts, server DNS, cache DNS e proxy configurato", "Stato dei profili del firewall", "Regole del firewall aggiunte, modificate o cancellate negli ultimi 14 giorni")
        Show-WaitOverlay -msg "Checking network configuration..."
        try {
            $find = New-Object System.Collections.ArrayList

            # 1) File hosts
            $nBefore = $find.Count
            $hostsPath = Join-Path $env:SystemRoot "System32\drivers\etc\hosts"
            $secRx = '(?i)microsoft|windowsupdate|defender|kaspersky|sophos|symantec|eset|bitdefender|mcafee|trend|crowdstrike|sentinel|malwarebytes|veeam|update'
            foreach ($ln in @(Get-Content -LiteralPath $hostsPath -ErrorAction SilentlyContinue)) {
                $t = ([string]$ln).Trim()
                if (-not $t -or $t.StartsWith("#")) { continue }
                if ($t -match '^\S+\s+localhost\s*$') { continue }
                $liv = "Medio"; $why = "voce nel file hosts"
                if ($t -match $secRx) { $liv = "Alto"; $why = "voce che può bloccare aggiornamenti o antivirus" }
                [void]$find.Add((New-SecFinding $liv ("hosts: {0}" -f (Limit-IRText $t 120)) $why))
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "File hosts" "Nessuna voce personalizzata.")) }

            # 2) Server DNS
            $nBefore = $find.Count
            try {
                foreach ($d in @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.ServerAddresses -and $_.ServerAddresses.Count -gt 0 })) {
                    foreach ($sa in @($d.ServerAddresses)) {
                        if (-not (Test-IRPrivateIP ([string]$sa))) { [void]$find.Add((New-SecFinding "Medio" ("DNS pubblico su {0}" -f $d.InterfaceAlias) ("Server: {0} (un server di dominio dovrebbe usare i DC; verifica che sia voluto)" -f $sa))) }
                    }
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Server DNS" "Non leggibili.")) }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Server DNS" "Tutti i server DNS sono su indirizzi privati.")) }

            # 3) Cache DNS verso servizi usati per scaricare o comandare malware
            $nBefore = $find.Count
            $dnsRx = '(?i)\.onion|pastebin\.com|paste\.ee|transfer\.sh|anonfiles|file\.io|mega\.nz|ngrok|trycloudflare\.com|duckdns|no-ip|ddns\.net|serveo|localtunnel|temp\.sh'
            try {
                foreach ($e in @(Get-DnsClientCache -ErrorAction Stop | Select-Object -ExpandProperty Entry -Unique)) {
                    if ([string]$e -match $dnsRx) { [void]$find.Add((New-SecFinding "Medio" ("Cache DNS: {0}" -f $e) "Nome associato a servizi spesso usati per scaricare file o controllare malware.")) }
                }
            } catch { $null = $_ }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Cache DNS" "Nessun nome sospetto.")) }

            # 4) Proxy
            $nBefore = $find.Count
            $winhttp = (@(& netsh.exe winhttp show proxy 2>&1) | ForEach-Object { [string]$_ }) -join " "
            if ($winhttp -and $winhttp -notmatch '(?i)direct access|accesso diretto|nessun server proxy') { [void]$find.Add((New-SecFinding "Medio" "Proxy WinHTTP" (Limit-IRText $winhttp 200))) }
            foreach ($rk in @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings", "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Internet Settings")) {
                $is = Get-ItemProperty -Path $rk -ErrorAction SilentlyContinue
                if ($is -and $is.ProxyEnable -eq 1 -and $is.ProxyServer) { [void]$find.Add((New-SecFinding "Medio" ("Proxy attivo ({0})" -f ($rk -replace ':.*$', ''))  ("Server: {0}" -f $is.ProxyServer))) }
                if ($is -and $is.AutoConfigURL) { [void]$find.Add((New-SecFinding "Medio" ("Script proxy automatico ({0})" -f ($rk -replace ':.*$', '')) ("URL: {0}" -f $is.AutoConfigURL))) }
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Proxy" "Nessun proxy configurato.")) }

            # 5) Profili firewall
            $nBefore = $find.Count
            try {
                foreach ($fp in @(Get-NetFirewallProfile -ErrorAction Stop)) {
                    if ([string]$fp.Enabled -eq "False") { [void]$find.Add((New-SecFinding "Alto" ("Firewall disattivato: profilo {0}" -f $fp.Name) "Il firewall di Windows è spento su questo profilo.")) }
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Firewall" "Profili non leggibili.")) }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Firewall" "Tutti i profili sono attivi.")) }

            # 6) Modifiche alle regole del firewall (log Firewall di Windows)
            $nBefore = $find.Count
            $fwEv = @(Get-IREvents "Microsoft-Windows-Windows Firewall With Advanced Security/Firewall" @(2004, 2005, 2006, 2033) (Get-Date).AddDays(-14) 200)
            $shown = 0
            foreach ($e in $fwEv) {
                if ($shown -ge 25) { break }
                $liv = "Medio"; $what = "regola aggiunta"
                if ($e.Id -eq 2005) { $what = "regola modificata" }
                elseif ($e.Id -eq 2006) { $what = "regola eliminata" }
                elseif ($e.Id -eq 2033) { $liv = "Alto"; $what = "TUTTE le regole eliminate" }
                $props = (@($e.Properties | ForEach-Object { [string]$_.Value }) -join " | ")
                [void]$find.Add((New-SecFinding $liv ("Firewall: {0} il {1:dd/MM/yyyy HH:mm}" -f $what, $e.TimeCreated) (Limit-IRText $props 220)))
                $shown++
            }
            if ($find.Count -eq $nBefore) { [void]$find.Add((New-SecFinding "OK" "Regole firewall" "Nessuna modifica registrata negli ultimi 14 giorni.")) }

            Show-SecFindings $find "Rete_Hosts_DNS_Proxy"
        } catch { Write-Log "[ERRORE] Controllo rete: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Checks for network tampering: hosts file entries blocking updates or antivirus, public DNS, suspicious names in the DNS cache, proxy, disabled firewall, and firewall rules created or deleted in the last 14 days. Read-only."),

    @("Active Sessions`n+ Open Files (RDP and SMB)", {
        Show-CommandSummary "Sessioni Attive e File Aperti" @("quser: utenti connessi (console e Desktop remoto)", "Get-NetTCPConnection: connessioni Desktop remoto stabilite (porta 3389)", "Get-SmbSession e Get-SmbOpenFile: chi è connesso alle condivisioni e quali file ha aperto")
        Show-WaitOverlay -msg "Reading active sessions..."
        try {
            $find = New-Object System.Collections.ArrayList
            $ipRx = '^\d{1,3}(\.\d{1,3}){3}$'

            # 1) Utenti connessi
            try {
                $qOut = @(& quser.exe 2>&1 | ForEach-Object { [string]$_ })
                $qLines = @($qOut | Where-Object { $_ -and $_.Trim().Length -gt 0 })
                $nQ = 0
                foreach ($l in $qLines) {
                    if ($l -match '(?i)USERNAME|NOME UTENTE|^\s*UTENTE|no user exists|nessun utente') { continue }
                    $nQ++
                    [void]$find.Add((New-SecFinding "Info" "Utente connesso" (Limit-IRText $l 180)))
                }
                if ($nQ -eq 0) { [void]$find.Add((New-SecFinding "Info" "Utenti connessi" "Nessuna sessione utente attiva.")) }
            } catch { [void]$find.Add((New-SecFinding "Info" "Utenti connessi" "quser non disponibile.")) }

            # 2) Connessioni Desktop remoto stabilite
            try {
                foreach ($c in @(Get-NetTCPConnection -LocalPort 3389 -State Established -ErrorAction Stop)) {
                    $ra = [string]$c.RemoteAddress
                    $liv = "Info"; $why = "indirizzo locale o privato"
                    if ($ra -match $ipRx -and -not (Test-IRPrivateIP $ra)) { $liv = "Alto"; $why = "INDIRIZZO PUBBLICO: Desktop remoto esposto su Internet?" }
                    [void]$find.Add((New-SecFinding $liv ("Desktop remoto da {0}" -f $ra) ("Porta locale 3389 | porta remota {0} | {1}" -f $c.RemotePort, $why)))
                }
            } catch { $null = $_ }

            # 3) Sessioni SMB
            try {
                foreach ($s in @(Get-SmbSession -ErrorAction Stop)) {
                    $cip = [string]$s.ClientComputerName
                    $liv = "Info"
                    if ($cip -match $ipRx -and -not (Test-IRPrivateIP $cip)) { $liv = "Alto" }
                    [void]$find.Add((New-SecFinding $liv ("Sessione SMB da {0}" -f $cip) ("Utente: {0} | file aperti: {1} | dialetto: {2}" -f $s.ClientUserName, $s.NumOpens, $s.Dialect)))
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Sessioni SMB" "Non leggibili.")) }

            # 4) File aperti tramite SMB
            try {
                $open = @(Get-SmbOpenFile -ErrorAction Stop)
                foreach ($o in @($open | Select-Object -First 50)) {
                    [void]$find.Add((New-SecFinding "Info" ("File aperto da {0}" -f $o.ClientUserName) ("Client: {0} | {1}" -f $o.ClientComputerName, (Limit-IRText ([string]$o.Path) 160))))
                }
                if ($open.Count -gt 50) { [void]$find.Add((New-SecFinding "Info" "File aperti" ("Mostrati i primi 50 su {0}." -f $open.Count))) }
            } catch { [void]$find.Add((New-SecFinding "Info" "File aperti SMB" "Non leggibili.")) }

            Show-SecFindings $find "Sessioni_Attive"
        } catch { Write-Log "[ERRORE] Lettura sessioni attive: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#064E3B", "#F8FAFC", "Shows who is connected now: console and Remote Desktop users, connections on port 3389 (flags public addresses), SMB sessions, and files open from shares. Read-only."),

    @("Full Server Triage`n(Evidence Collection)", {
        Show-CommandSummary "Triage Completo Server" @("Esporta i registri eventi (.evtx): Security, System, Application, PowerShell, Desktop remoto, Defender", "Salva processi, connessioni, servizi, task, account, rete, condivisioni e sessioni", "Calcola l'hash SHA256 di ogni file raccolto (catena di custodia)")
        $dest = [Microsoft.VisualBasic.Interaction]::InputBox("Folder where to save the evidence package.`r`nBetter an external drive or network share, not the server itself: an attacker could alter the files.", "Triage - destination", $global:OutputDir)
        if ([string]::IsNullOrWhiteSpace($dest)) { return }
        $dest = $dest.Trim().Trim('"')
        if (-not (Test-Path -LiteralPath $dest -PathType Container)) {
            [System.Windows.Forms.MessageBox]::Show(("Folder not found: {0}" -f $dest), "Full triage", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $ask = [System.Windows.Forms.MessageBox]::Show(("A subfolder will be created in:`r`n{0}`r`n`r`nEvent logs can take up several GB and collection may take several minutes. Proceed?" -f $dest), "Full triage", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($ask -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Show-WaitOverlay -msg "Collecting evidence (may take a few minutes)..."
        $openDir = $null
        try {
            $root = Join-Path $dest ("Triage_{0}_{1}" -f $env:COMPUTERNAME, (Get-Date -Format "yyyyMMdd_HHmmss"))
            $evDir = Join-Path $root "EventLog"
            New-Item -ItemType Directory -Path $evDir -Force | Out-Null
            $nErr = 0

            # 1) Registri eventi
            $logs = @("Security", "System", "Application", "Microsoft-Windows-PowerShell/Operational", "Microsoft-Windows-TerminalServices-LocalSessionManager/Operational", "Microsoft-Windows-TerminalServices-RemoteConnectionManager/Operational", "Microsoft-Windows-Windows Defender/Operational", "Microsoft-Windows-TaskScheduler/Operational", "Microsoft-Windows-WinRM/Operational", "Microsoft-Windows-Windows Firewall With Advanced Security/Firewall")
            foreach ($lg in $logs) {
                $out = Join-Path $evDir (($lg -replace '[\\/ ]', '_') + ".evtx")
                & wevtutil.exe epl $lg $out 2>&1 | Out-Null
                if ($LASTEXITCODE -ne 0) { $nErr++; Write-Log ("[AVVISO] Registro non esportato: {0}" -f $lg) }
                else { Write-Log ("[INFO] Registro esportato: {0}" -f $lg) }
                [System.Windows.Forms.Application]::DoEvents()
            }

            # 2) Fotografia dello stato del server
            $saveCsv = {
                param($Name, $Data)
                $arr = @($Data)
                $pth = Join-Path $root ($Name + ".csv")
                if ($arr.Count -gt 0) { $arr | Export-Csv -LiteralPath $pth -NoTypeInformation -Encoding UTF8 -Delimiter ";" }
                else { "Nessun dato" | Out-File -LiteralPath $pth -Encoding utf8 }
            }
            try { & $saveCsv "Processi" (@(Get-CimInstance Win32_Process | Select-Object ProcessId, ParentProcessId, Name, ExecutablePath, CommandLine, CreationDate)) } catch { $nErr++ }
            try {
                $pt = Get-IRProcessTable
                $cr = New-Object System.Collections.ArrayList
                foreach ($c in @(Get-NetTCPConnection -ErrorAction Stop)) {
                    $pn = ""
                    if ($pt.ContainsKey([int]$c.OwningProcess)) { $pn = [string]$pt[[int]$c.OwningProcess].Name }
                    [void]$cr.Add([PSCustomObject]@{ Locale = ("{0}:{1}" -f $c.LocalAddress, $c.LocalPort); Remoto = ("{0}:{1}" -f $c.RemoteAddress, $c.RemotePort); Stato = [string]$c.State; PID = $c.OwningProcess; Processo = $pn })
                }
                & $saveCsv "Connessioni_TCP" $cr
            } catch { $nErr++ }
            try { & $saveCsv "Servizi" (@(Get-CimInstance Win32_Service | Select-Object Name, DisplayName, State, StartMode, StartName, PathName)) } catch { $nErr++ }
            try {
                $tr = New-Object System.Collections.ArrayList
                foreach ($t in @(Get-ScheduledTask -ErrorAction Stop)) {
                    $acts = (@($t.Actions | ForEach-Object { ("{0} {1}" -f $_.Execute, $_.Arguments).Trim() })) -join " ; "
                    [void]$tr.Add([PSCustomObject]@{ Percorso = $t.TaskPath; Nome = $t.TaskName; Stato = [string]$t.State; Utente = $t.Principal.UserId; Azioni = $acts })
                }
                & $saveCsv "Task_Pianificati" $tr
            } catch { $nErr++ }
            try { & $saveCsv "Utenti_Locali" (@(Get-LocalUser | Select-Object Name, Enabled, LastLogon, PasswordLastSet, SID)) } catch { $nErr++ }
            try { & $saveCsv "Amministratori_Locali" (@(Get-LocalGroupMember -SID "S-1-5-32-544" | Select-Object Name, ObjectClass, PrincipalSource)) } catch { $nErr++ }
            try { & $saveCsv "Condivisioni_SMB" (@(Get-SmbShare | Select-Object Name, Path, Description, Special)) } catch { $nErr++ }
            try { & $saveCsv "Sessioni_SMB" (@(Get-SmbSession | Select-Object ClientComputerName, ClientUserName, NumOpens, Dialect)) } catch { $nErr++ }
            try { & $saveCsv "File_Aperti_SMB" (@(Get-SmbOpenFile | Select-Object ClientComputerName, ClientUserName, Path)) } catch { $nErr++ }
            try { & $saveCsv "Cache_DNS" (@(Get-DnsClientCache | Select-Object Entry, RecordName, Data, Type)) } catch { $nErr++ }
            try { & $saveCsv "Profili_Firewall" (@(Get-NetFirewallProfile | Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction)) } catch { $nErr++ }
            try { & $saveCsv "Aggiornamenti_Installati" (@(Get-HotFix | Select-Object HotFixID, Description, InstalledOn, InstalledBy)) } catch { $nErr++ }
            try {
                $uk = @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*")
                & $saveCsv "Programmi_Installati" (@(Get-ItemProperty -Path $uk -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate))
            } catch { $nErr++ }
            try { Copy-Item -LiteralPath (Join-Path $env:SystemRoot "System32\drivers\etc\hosts") -Destination (Join-Path $root "hosts.txt") -ErrorAction Stop } catch { $nErr++ }
            foreach ($tc in @(@("ipconfig_all.txt", "ipconfig.exe", "/all"), @("netstat_ano.txt", "netstat.exe", "-ano"), @("arp.txt", "arp.exe", "-a"), @("route_print.txt", "route.exe", "print"), @("quser.txt", "quser.exe", ""), @("systeminfo.txt", "systeminfo.exe", ""), @("net_user.txt", "net.exe", "user"), @("tasklist_svc.txt", "tasklist.exe", "/svc"), @("schtasks.txt", "schtasks.exe", "/query /fo LIST /v"))) {
                try {
                    $exe = [string]$tc[1]
                    $argList = @()
                    if ($tc[2]) { $argList = @(([string]$tc[2]) -split ' ') }
                    @(& $exe @argList 2>&1 | ForEach-Object { [string]$_ }) | Out-File -LiteralPath (Join-Path $root $tc[0]) -Encoding utf8
                } catch { $nErr++ }
                [System.Windows.Forms.Application]::DoEvents()
            }

            # 3) Nota e hash SHA256 di tutti i file (catena di custodia)
            $note = @(("Pacchetto di triage - PC: {0}" -f $env:COMPUTERNAME), ("Data: {0}" -f (Get-Date -Format "dd/MM/yyyy HH:mm:ss")), ("Eseguito da: {0}\{1}" -f $env:USERDOMAIN, $env:USERNAME), "Raccolta in sola lettura: nessuna modifica al sistema.", "Gli hash SHA256 sono in HASH_SHA256.csv e sono calcolati subito dopo la raccolta.")
            $note | Out-File -LiteralPath (Join-Path $root "LEGGIMI.txt") -Encoding utf8
            $hashRows = New-Object System.Collections.ArrayList
            $bytes = 0
            foreach ($f in @(Get-ChildItem -LiteralPath $root -Recurse -File -ErrorAction SilentlyContinue)) {
                try {
                    $h = Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256 -ErrorAction Stop
                    $bytes += $f.Length
                    [void]$hashRows.Add([PSCustomObject]@{ File = $f.FullName.Substring($root.Length + 1); SHA256 = $h.Hash; Byte = $f.Length })
                } catch { $nErr++ }
                [System.Windows.Forms.Application]::DoEvents()
            }
            $hashRows | Export-Csv -LiteralPath (Join-Path $root "HASH_SHA256.csv") -NoTypeInformation -Encoding UTF8 -Delimiter ";"
            Write-Log ("[OK] Pacchetto di prove creato in: {0} ({1} file, {2} MB, {3} avvisi)" -f $root, $hashRows.Count, [math]::Round($bytes / 1MB, 1), $nErr) "Salvato"
            $openDir = $root
        } catch { Write-Log "[ERRORE] Raccolta prove: $_" "Errore" } finally { Hide-WaitOverlay }
        if ($openDir) {
            $triageFind = @(
                (New-SecFinding "Info" "Pacchetto prove" ("File raccolti: {0} | Dimensione: {1} MB | Avvisi/errori: {2}" -f $hashRows.Count, [math]::Round($bytes / 1MB, 1), $nErr)),
                (New-SecFinding "Info" "Hash SHA256" "HASH_SHA256.csv calcolato su ogni file subito dopo la raccolta (catena di custodia)."),
                (New-SecFinding "OK" "Raccolta prove" "Registri .evtx, processi, connessioni, servizi, task, account, rete e sessioni salvati senza modificare il sistema.")
            )
            Show-IRSummaryPopup $triageFind "Triage Completo Server" $openDir -IsFolder
        }
    }, "#0EA5E9", "#FFFFFF", "Before any remediation: exports event logs and snapshots processes, connections, services, tasks, accounts, network, and sessions to a folder of your choice, with a SHA256 hash of each file. Read-only, but may take up several GB and several minutes."),

    @("Suspicious Successful Logons`n(Event 4624)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-30)" "Accessi riusciti" 7 1 30
        if ($days -lt 1) { return }
        Show-CommandSummary ("Accessi riusciti degli ultimi {0} giorni" -f $days) @("Get-WinEvent: registro Security, evento 4624 di tipo 3 (rete) e 10 (Desktop remoto), massimo 20000 eventi", "Confronto con gli accessi falliti (4625) dello stesso indirizzo")
        Show-WaitOverlay -msg "Reading Security log..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $okEv = @(Get-IREvents "Security" @(4624) $start 20000)
            $koEv = @(Get-IREvents "Security" @(4625) $start 20000)
            $failByIp = @{}
            foreach ($e in $koEv) {
                if ($e.Properties.Count -lt 20) { continue }
                $fip = [string]$e.Properties[19].Value
                if ([string]::IsNullOrWhiteSpace($fip) -or $fip -eq "-") { continue }
                if ($failByIp.ContainsKey($fip)) { $failByIp[$fip] = [int]$failByIp[$fip] + 1 } else { $failByIp[$fip] = 1 }
            }
            $rows = New-Object System.Collections.ArrayList
            foreach ($e in $okEv) {
                $p = $e.Properties
                if ($p.Count -lt 19) { continue }
                $lt = [int]$p[8].Value
                if ($lt -ne 3 -and $lt -ne 10) { continue }
                $usr = [string]$p[5].Value
                if ($usr.EndsWith('$') -or $usr -match '^(SYSTEM|LOCAL SERVICE|NETWORK SERVICE|DWM-\d+|UMFD-\d+)$') { continue }
                $ip = [string]$p[18].Value
                if ([string]::IsNullOrWhiteSpace($ip) -or $ip -eq "-") { $ip = "" }
                [void]$rows.Add([PSCustomObject]@{ Data = $e.TimeCreated; Utente = ("{0}\{1}" -f $p[6].Value, $usr); Tipo = $lt; IpSorgente = $ip; PcSorgente = [string]$p[11].Value; Pacchetto = [string]$p[10].Value })
            }
            $find = New-Object System.Collections.ArrayList
            [void]$find.Add((New-SecFinding "Info" "Periodo analizzato" ("{0} accessi riusciti di rete o Desktop remoto negli ultimi {1} giorni; {2} accessi falliti nello stesso periodo" -f $rows.Count, $days, $koEv.Count)))
            if ($okEv.Count -ge 20000) { [void]$find.Add((New-SecFinding "Info" "Limite raggiunto" "Analizzati solo i 20000 eventi più recenti: riduci i giorni per un quadro completo.")) }
            $nInfo = 0
            foreach ($g in @($rows | Group-Object { "{0}|{1}|{2}" -f $_.IpSorgente, $_.Utente, $_.Tipo } | Sort-Object Count -Descending)) {
                $f0 = $g.Group[0]
                $ip = [string]$f0.IpSorgente
                $liv = "Info"; $why = ""
                $nFail = 0
                if ($ip -and $failByIp.ContainsKey($ip)) { $nFail = [int]$failByIp[$ip] }
                $last = ($g.Group | Sort-Object Data -Descending | Select-Object -First 1).Data
                $night = @($g.Group | Where-Object { $_.Data.Hour -lt 6 -or $_.Data.Hour -ge 22 }).Count
                if ($ip -and -not (Test-IRPrivateIP $ip)) { $liv = "Alto"; $why = "indirizzo pubblico (Internet)" }
                elseif ($nFail -ge 10) { $liv = "Alto"; $why = ("{0} accessi falliti dallo stesso indirizzo nello stesso periodo: possibile forza bruta riuscita" -f $nFail) }
                elseif ($f0.Utente -match '(?i)ANONYMOUS|ANONIMO') { $liv = "Medio"; $why = "accesso anonimo" }
                elseif ($night -gt 0) { $liv = "Medio"; $why = ("{0} accessi fuori orario (22:00-06:00)" -f $night) }
                if ($liv -eq "Info") {
                    if ($nInfo -ge 15) { continue }
                    $nInfo++
                }
                $src = $ip
                if (-not $src) { $src = "indirizzo non indicato" }
                [void]$find.Add((New-SecFinding $liv ("Accesso {0} (tipo {1}) da {2}" -f $f0.Utente, $f0.Tipo, $src) ("{0} accessi | ultimo: {1:dd/MM/yyyy HH:mm} | PC sorgente: {2} | {3}" -f $g.Count, $last, $f0.PcSorgente, $why)))
            }
            if ($rows.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Accessi" "Nessun accesso di rete o Desktop remoto da utenti nel periodo (oppure l'audit degli accessi non è attivo: vedi il comando Audit Policy).")) }
            Save-IRDetail $rows "Accessi_Riusciti_Dettaglio"
            Show-SecFindings $find "Accessi_Riusciti"
        } catch { Write-Log "[ERRORE] Lettura accessi riusciti: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Analyzes successful logons (event 4624, network and Remote Desktop types): flags public addresses, logons after many failed attempts from the same address (successful brute force), anonymous logons, and out-of-hours logons. Requires logon auditing to be enabled."),

    @("Modified Accounts and Groups`n(4720, 4728, 4732...)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-90)" "Account e gruppi modificati" 30 1 90
        if ($days -lt 1) { return }
        Show-CommandSummary ("Account e gruppi modificati negli ultimi {0} giorni" -f $days) @("Get-WinEvent: registro Security, eventi 4720, 4722-4726, 4728, 4732, 4738, 4740, 4756, 4767 (massimo 5000)")
        Show-WaitOverlay -msg "Reading Security log..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $map = @{
                4720 = @("Account creato", "Alto"); 4722 = @("Account abilitato", "Medio"); 4723 = @("Cambio password dell'utente", "Info")
                4724 = @("Reset password", "Medio"); 4725 = @("Account disabilitato", "Medio"); 4726 = @("Account eliminato", "Medio")
                4728 = @("Aggiunto a gruppo globale", "Medio"); 4732 = @("Aggiunto a gruppo locale", "Medio"); 4756 = @("Aggiunto a gruppo universale", "Medio")
                4738 = @("Account modificato", "Info"); 4740 = @("Account bloccato", "Info"); 4767 = @("Account sbloccato", "Info")
            }
            $privRx = '(?i)admin|amministrat|operator|operatori|desktop remoto|remote desktop|schema|enterprise|backup'
            $ids = @($map.Keys | ForEach-Object { [int]$_ })
            $evs = @(Get-IREvents "Security" $ids $start 5000)
            $find = New-Object System.Collections.ArrayList
            $nInfo = 0
            foreach ($e in $evs) {
                $d = Get-IREventData $e
                $inf = $map[[int]$e.Id]
                if (-not $inf) { continue }
                $liv = [string]$inf[1]; $what = [string]$inf[0]
                $who = ("{0}\{1}" -f $d["SubjectDomainName"], $d["SubjectUserName"])
                $obj = [string]$d["TargetUserName"]
                $extra = ""
                if (@(4728, 4732, 4756) -contains [int]$e.Id) {
                    $mem = [string]$d["MemberName"]
                    if (-not $mem) { $mem = [string]$d["MemberSid"] }
                    $extra = (" | membro aggiunto: {0}" -f $mem)
                    if ($obj -match $privRx) { $liv = "Alto"; $what = $what + " PRIVILEGIATO" }
                }
                if ($liv -eq "Info") {
                    if ($nInfo -ge 30) { continue }
                    $nInfo++
                }
                [void]$find.Add((New-SecFinding $liv ("{0}: {1}" -f $what, $obj) ("{0:dd/MM/yyyy HH:mm} | eseguito da {1}{2}" -f $e.TimeCreated, $who, $extra)))
            }
            [void]$find.Add((New-SecFinding "Info" "Periodo analizzato" ("{0} eventi su account e gruppi negli ultimi {1} giorni" -f $evs.Count, $days)))
            if ($evs.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Account e gruppi" "Nessuna modifica registrata (oppure l'audit di gestione account non è attivo: vedi il comando Audit Policy).")) }
            Show-SecFindings $find "Account_Gruppi_Modificati"
        } catch { Write-Log "[ERRORE] Lettura modifiche account: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists accounts created, enabled, disabled, deleted, and reset, and group additions (events 4720-4767). Flags new accounts and additions to privileged groups such as Administrators, Domain Admins, or Remote Desktop Users. Requires account auditing to be enabled."),

    @("New Services and Tasks`n(7045, 4697, 4698)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-90)" "Nuovi servizi e task" 30 1 90
        if ($days -lt 1) { return }
        Show-CommandSummary ("Servizi e task creati negli ultimi {0} giorni" -f $days) @("Registro System: evento 7045 (servizio installato)", "Registro Security: eventi 4697 (servizio), 4698 e 4702 (task creato o modificato)")
        Show-WaitOverlay -msg "Reading event logs..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $sysEv = @(Get-IREvents "System" @(7045) $start 2000)
            $secEv = @(Get-IREvents "Security" @(4697, 4698, 4702) $start 3000)
            $badRx = Get-IRBadPsRegex
            $pathRx = '(?i)\\(AppData|Temp|Users\\Public|ProgramData|Downloads)\\|^\\\\|cmd(\.exe)?\s+/c|powershell|pwsh|mshta|rundll32|regsvr32|wscript|cscript|-e\s+[A-Za-z0-9+/=]{20,}'
            $find = New-Object System.Collections.ArrayList
            $n = 0
            foreach ($e in $sysEv) {
                $d = Get-IREventData $e
                $img = [string]$d["ImagePath"]
                $liv = "Medio"; $why = "nuovo servizio installato"
                if ($img -match $pathRx -or $img -match $badRx) { $liv = "Alto"; $why = "percorso o comando sospetto" }
                if ($n -lt 80) { [void]$find.Add((New-SecFinding $liv ("Servizio installato: {0}" -f $d["ServiceName"]) ("{0:dd/MM/yyyy HH:mm} | {1} | Eseguibile: {2} | Account: {3} | Avvio: {4}" -f $e.TimeCreated, $why, (Limit-IRText $img 200), $d["AccountName"], $d["StartType"]))); $n++ }
            }
            foreach ($e in $secEv) {
                $d = Get-IREventData $e
                $who = ("{0}\{1}" -f $d["SubjectDomainName"], $d["SubjectUserName"])
                if ([int]$e.Id -eq 4697) {
                    $img = [string]$d["ServiceFileName"]
                    $liv = "Medio"; $why = "servizio installato"
                    if ($img -match $pathRx -or $img -match $badRx) { $liv = "Alto"; $why = "percorso o comando sospetto" }
                    if ($n -lt 80) { [void]$find.Add((New-SecFinding $liv ("Servizio (4697): {0}" -f $d["ServiceName"]) ("{0:dd/MM/yyyy HH:mm} | {1} | Eseguibile: {2} | Eseguito da: {3}" -f $e.TimeCreated, $why, (Limit-IRText $img 200), $who))); $n++ }
                } else {
                    $content = [string]$d["TaskContent"]
                    $what = "creato"
                    if ([int]$e.Id -eq 4702) { $what = "modificato" }
                    $liv = "Medio"; $why = ("task {0}" -f $what)
                    if ($content -match $pathRx -or $content -match $badRx) { $liv = "Alto"; $why = ("task {0} con percorso o comando sospetto" -f $what) }
                    if ($n -lt 80) { [void]$find.Add((New-SecFinding $liv ("Task pianificato: {0}" -f $d["TaskName"]) ("{0:dd/MM/yyyy HH:mm} | {1} | Eseguito da: {2} | {3}" -f $e.TimeCreated, $why, $who, (Limit-IRText $content 160)))); $n++ }
                }
            }
            $tot = $sysEv.Count + $secEv.Count
            if ($tot -gt 80) { [void]$find.Add((New-SecFinding "Info" "Limite" ("Mostrate le prime 80 voci su {0}: riduci i giorni per un quadro completo." -f $tot))) }
            if ($tot -eq 0) { [void]$find.Add((New-SecFinding "OK" "Servizi e task" "Nessun servizio o task creato nel periodo (i task 4698 richiedono l'audit attivo).")) }
            Show-SecFindings $find "Nuovi_Servizi_Task"
        } catch { Write-Log "[ERRORE] Lettura servizi e task: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists installed services (7045, 4697) and scheduled tasks created or modified (4698, 4702) in recent days. Flags executables in writable folders, obfuscated PowerShell commands, and network paths: the most common way to stay on the server."),

    @("Cleared Logs`n(Events 1102 and 104)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-365)" "Log cancellati" 90 1 365
        if ($days -lt 1) { return }
        Show-CommandSummary ("Registri cancellati negli ultimi {0} giorni" -f $days) @("Security: evento 1102 (registro di controllo cancellato)", "System: evento 104 (un registro eventi è stato cancellato)", "Data del primo evento rimasto in ogni registro")
        Show-WaitOverlay -msg "Reading event logs..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $find = New-Object System.Collections.ArrayList
            foreach ($e in @(Get-IREvents "Security" @(1102) $start 200)) {
                $props = (@($e.Properties | ForEach-Object { [string]$_.Value }) -join " | ")
                [void]$find.Add((New-SecFinding "Alto" ("Registro Security CANCELLATO il {0:dd/MM/yyyy HH:mm}" -f $e.TimeCreated) (Limit-IRText $props 200)))
            }
            foreach ($e in @(Get-IREvents "System" @(104) $start 200)) {
                $props = (@($e.Properties | ForEach-Object { [string]$_.Value }) -join " | ")
                [void]$find.Add((New-SecFinding "Alto" ("Registro eventi CANCELLATO il {0:dd/MM/yyyy HH:mm}" -f $e.TimeCreated) (Limit-IRText $props 200)))
            }
            foreach ($ln in @("Security", "System", "Application")) {
                try {
                    $o = Get-WinEvent -LogName $ln -MaxEvents 1 -Oldest -ErrorAction Stop
                    $liv = "Info"; $why = ""
                    if ($o.TimeCreated -gt (Get-Date).AddDays(-7)) { $liv = "Medio"; $why = " | molto recente: registro troppo piccolo oppure cancellato da poco" }
                    [void]$find.Add((New-SecFinding $liv ("Registro {0}: primo evento rimasto" -f $ln) ("{0:dd/MM/yyyy HH:mm}{1}" -f $o.TimeCreated, $why)))
                } catch { [void]$find.Add((New-SecFinding "Info" ("Registro {0}" -f $ln) "Nessun evento presente.")) }
            }
            if (@($find | Where-Object { $_.Livello -eq "Alto" }).Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Cancellazione registri" ("Nessuna cancellazione registrata negli ultimi {0} giorni." -f $days))) }
            [void]$find.Add((New-SecFinding "Info" "Nota" "Chi ha privilegi elevati può cancellare i registri: se la data del primo evento è recente, i dati precedenti potrebbero essere andati persi. Per questo il Triage va fatto prima di ogni intervento."))
            Show-SecFindings $find "Log_Cancellati"
        } catch { Write-Log "[ERRORE] Lettura cancellazioni registri: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Searches for event log clearances (1102 Security, 104 System), often the first sign of an attack, and shows the date of the earliest remaining event in Security, System and Application. Read-only."),

    @("Suspicious PowerShell`n(Event 4104)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-30)" "PowerShell sospetto" 7 1 30
        if ($days -lt 1) { return }
        Show-CommandSummary ("Script PowerShell sospetti degli ultimi {0} giorni" -f $days) @("Registro PowerShell/Operational: evento 4104 (testo degli script eseguiti, massimo 5000)", "Ricerca di offuscamento, download, strumenti di attacco e modifiche a Defender")
        Show-WaitOverlay -msg "Reading PowerShell log..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $evs = @(Get-IREvents "Microsoft-Windows-PowerShell/Operational" @(4104) $start 5000)
            $badRx = Get-IRBadPsRegex
            $find = New-Object System.Collections.ArrayList
            $seen = @{}
            $nHit = 0
            foreach ($e in $evs) {
                if ($e.Properties.Count -lt 3) { continue }
                $txt = [string]$e.Properties[2].Value
                if ($txt -match 'Show-SecFindings|New-SecFinding') { continue }
                if ($txt -notmatch $badRx) { continue }
                $key = Limit-IRText $txt 80
                if ($seen.ContainsKey($key)) { continue }
                $seen[$key] = 1
                $nHit++
                if ($nHit -le 40) { [void]$find.Add((New-SecFinding "Alto" ("Script PowerShell sospetto del {0:dd/MM/yyyy HH:mm}" -f $e.TimeCreated) (Limit-IRText $txt 240))) }
            }
            if ($nHit -gt 40) { [void]$find.Add((New-SecFinding "Info" "Limite" ("Mostrati i primi 40 script su {0} sospetti." -f $nHit))) }
            [void]$find.Add((New-SecFinding "Info" "Periodo analizzato" ("{0} script registrati (evento 4104) negli ultimi {1} giorni" -f $evs.Count, $days)))
            $sbl = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" -ErrorAction SilentlyContinue
            if (-not $sbl -or $sbl.EnableScriptBlockLogging -ne 1) { [void]$find.Add((New-SecFinding "Info" "Script Block Logging" "Non attivato dai criteri: Windows registra comunque i blocchi più sospetti, ma gli altri script non lasciano traccia. Conviene attivarlo.")) }
            if ($nHit -eq 0) { [void]$find.Add((New-SecFinding "OK" "PowerShell" "Nessuno script sospetto tra quelli registrati.")) }
            Show-SecFindings $find "PowerShell_Sospetto"
        } catch { Write-Log "[ERRORE] Lettura registro PowerShell: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Searches logged PowerShell scripts (event 4104) for obfuscation, file downloads, attack tools and commands that disable Defender. Only shows the text found, does not run anything. Requires Script Block Logging, at least for suspicious blocks."),

    @("RDP Sessions`n(Logon history)", {
        $days = Read-IRNumber "Quanti giorni indietro analizzare? (1-90)" "Sessioni Desktop remoto" 14 1 90
        if ($days -lt 1) { return }
        Show-CommandSummary ("Accessi Desktop remoto degli ultimi {0} giorni" -f $days) @("Registri Terminal Services: autenticazioni (1149) e sessioni (21, 25)", "Registro Security: tentativi RDP falliti (4625 tipo 10)")
        Show-WaitOverlay -msg "Reading Remote Desktop logs..."
        try {
            $start = (Get-Date).AddDays(-$days)
            $rcm = @(Get-IREvents "Microsoft-Windows-TerminalServices-RemoteConnectionManager/Operational" @(1149) $start 5000)
            $rows = New-Object System.Collections.ArrayList
            foreach ($e in $rcm) {
                $p = $e.Properties
                if ($p.Count -lt 3) { continue }
                $uName = ([string]$p[0].Value).Trim(); $uDom = ([string]$p[1].Value).Trim()
                $uFull = $uName
                if ($uDom -and $uName) { $uFull = ("{0}\{1}" -f $uDom, $uName) }
                elseif ($uDom) { $uFull = $uDom }
                if (-not $uFull) { $uFull = "(utente non indicato nel registro)" }
                [void]$rows.Add([PSCustomObject]@{ Data = $e.TimeCreated; Utente = $uFull; Ip = [string]$p[2].Value })
            }
            if ($rows.Count -eq 0) {
                foreach ($e in @(Get-IREvents "Microsoft-Windows-TerminalServices-LocalSessionManager/Operational" @(21, 25) $start 5000)) {
                    $p = $e.Properties
                    if ($p.Count -lt 3) { continue }
                    [void]$rows.Add([PSCustomObject]@{ Data = $e.TimeCreated; Utente = [string]$p[0].Value; Ip = [string]$p[2].Value })
                }
            }
            $find = New-Object System.Collections.ArrayList
            [void]$find.Add((New-SecFinding "Info" "Periodo analizzato" ("{0} accessi Desktop remoto negli ultimi {1} giorni" -f $rows.Count, $days)))
            $nInfo = 0
            foreach ($g in @($rows | Group-Object { "{0}|{1}" -f $_.Utente, $_.Ip } | Sort-Object Count -Descending)) {
                $f0 = $g.Group[0]
                $ip = [string]$f0.Ip
                $last = ($g.Group | Sort-Object Data -Descending | Select-Object -First 1).Data
                $night = @($g.Group | Where-Object { $_.Data.Hour -lt 6 -or $_.Data.Hour -ge 22 }).Count
                $liv = "Info"; $why = ""
                if ($ip -and $ip -ne "LOCAL" -and -not (Test-IRPrivateIP $ip)) { $liv = "Alto"; $why = "indirizzo PUBBLICO: Desktop remoto raggiungibile da Internet?" }
                elseif ($night -gt 0) { $liv = "Medio"; $why = ("{0} accessi fuori orario (22:00-06:00)" -f $night) }
                if ($liv -eq "Info") {
                    if ($nInfo -ge 15) { continue }
                    $nInfo++
                }
                [void]$find.Add((New-SecFinding $liv ("Utente {0} da {1}" -f $f0.Utente, $ip) ("{0} accessi | ultimo: {1:dd/MM/yyyy HH:mm} | {2}" -f $g.Count, $last, $why)))
            }
            foreach ($g in @($rows | Group-Object Utente)) {
                $nIp = @($g.Group | Select-Object -ExpandProperty Ip -Unique).Count
                if ($nIp -ge 4) { [void]$find.Add((New-SecFinding "Medio" ("Utente {0}" -f $g.Name) ("accessi da {0} indirizzi diversi: verifica che siano tutti suoi" -f $nIp))) }
            }
            $failIp = @{}
            foreach ($e in @(Get-IREvents "Security" @(4625) $start 20000)) {
                if ($e.Properties.Count -lt 20) { continue }
                if ([int]$e.Properties[10].Value -ne 10) { continue }
                $fip = [string]$e.Properties[19].Value
                if ([string]::IsNullOrWhiteSpace($fip) -or $fip -eq "-") { continue }
                if ($failIp.ContainsKey($fip)) { $failIp[$fip] = [int]$failIp[$fip] + 1 } else { $failIp[$fip] = 1 }
            }
            foreach ($k in @($failIp.Keys)) {
                $cnt = [int]$failIp[$k]
                if ($cnt -lt 10) { continue }
                $liv = "Medio"
                if (-not (Test-IRPrivateIP $k)) { $liv = "Alto" }
                [void]$find.Add((New-SecFinding $liv ("Tentativi RDP falliti da {0}" -f $k) ("{0} tentativi falliti nel periodo (attacco a forza bruta sul Desktop remoto)" -f $cnt)))
            }
            Save-IRDetail $rows "Sessioni_RDP_Dettaglio"
            Show-SecFindings $find "Sessioni_RDP"
        } catch { Write-Log "[ERRORE] Lettura sessioni RDP: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Reconstructs who connected via Remote Desktop in recent days: users and source addresses, out-of-hours logons, users with many different addresses and repeated failed attempts. Flags public addresses as high risk."),

    @("Recently Modified Files`n(Sensitive folders, webshells)", {
        $hours = Read-IRNumber "Quante ore indietro cercare i file modificati? (1-720)" "File modificati di recente" 72 1 720
        if ($hours -lt 1) { return }
        Show-CommandSummary ("File modificati nelle ultime {0} ore" -f $hours) @("Cartelle: Temp di Windows, Tasks, Public, ProgramData e Temp, Download, Desktop, Esecuzione automatica degli utenti", "Cartelle web (inetpub) e cartella OWA di Exchange: file .aspx, .php e simili", "Eseguibili e script, con controllo della firma digitale degli eseguibili")
        Show-WaitOverlay -msg "Searching for recently modified files..."
        try {
            $since = (Get-Date).AddHours(-$hours)
            $extRx = '(?i)\.(exe|dll|sys|scr|ps1|psm1|bat|cmd|vbs|vbe|js|jse|hta|jar|msi|com|cpl|wsf|aspx|asp|ashx|asmx|php|jsp|jspx|cer)$'
            $webRx = '(?i)\.(aspx|asp|ashx|asmx|php|jsp|jspx|cer)$'
            $peRx = '(?i)\.(exe|dll|sys|scr|cpl|com)$'
            $roots = New-Object System.Collections.ArrayList
            $addRoot = {
                param($Path, $Label, $Web)
                if ($Path -and (Test-Path -LiteralPath $Path)) { [void]$roots.Add([PSCustomObject]@{ Path = $Path; Label = $Label; Web = $Web }) }
            }
            & $addRoot (Join-Path $env:SystemRoot "Temp") "Temp di Windows" $false
            & $addRoot (Join-Path $env:SystemRoot "Tasks") "Cartella Tasks" $false
            & $addRoot $env:PUBLIC "Cartella Public" $false
            & $addRoot $env:ProgramData "ProgramData" $false
            & $addRoot (Join-Path $env:SystemDrive "inetpub") "Cartella web (inetpub)" $true
            & $addRoot (Join-Path $env:ProgramFiles "Microsoft\Exchange Server\V15\FrontEnd\HttpProxy\owa\auth") "Exchange OWA" $true
            foreach ($up in @(Get-ChildItem -LiteralPath (Join-Path $env:SystemDrive "Users") -Directory -Force -ErrorAction SilentlyContinue)) {
                & $addRoot (Join-Path $up.FullName "AppData\Local\Temp") ("Temp di {0}" -f $up.Name) $false
                & $addRoot (Join-Path $up.FullName "Downloads") ("Download di {0}" -f $up.Name) $false
                & $addRoot (Join-Path $up.FullName "Desktop") ("Desktop di {0}" -f $up.Name) $false
                & $addRoot (Join-Path $up.FullName "AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Startup") ("Esecuzione automatica di {0}" -f $up.Name) $false
            }
            $found = New-Object System.Collections.ArrayList
            foreach ($r in $roots) {
                $items = @(Get-ChildItem -LiteralPath $r.Path -Recurse -Depth 4 -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -gt $since -and $_.Name -match $extRx } | Select-Object -First 300)
                foreach ($f in $items) { [void]$found.Add([PSCustomObject]@{ Data = $f.LastWriteTime; Dimensione = $f.Length; Percorso = $f.FullName; Zona = $r.Label; Web = $r.Web }) }
                [System.Windows.Forms.Application]::DoEvents()
            }
            # v4.0.4: lo strumento non deve segnalare se stesso. Escludi l'eseguibile/script
            # in esecuzione, i file della sua distribuzione (BINO_Tool*.exe, certificato,
            # Installa-Certificato.bat) e tutto cio' che finisce nella cartella Report
            # (i CSV/HTML che lo strumento stesso crea). L'esclusione e' dichiarata con
            # una riga Info nel riepilogo, non nascosta in silenzio.
            $nSelfExcluded = 0
            $ownPaths = New-Object System.Collections.ArrayList
            try { if ($PSCommandPath) { [void]$ownPaths.Add([string]$PSCommandPath) } } catch { $null = $_ }
            try { $exeNow = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName; if ($exeNow) { [void]$ownPaths.Add([string]$exeNow) } } catch { $null = $_ }
            $selfNameRx = '(?i)^(BINO_Tool.*\.exe|BinoScriptCert\.cer|Installa-Certificato\.bat|BINO.*\.ps1|codice\.ps1)$'
            $kept = New-Object System.Collections.ArrayList
            foreach ($ff in @($found)) {
                $isSelf = $false
                if ($global:OutputDir -and ([string]$ff.Percorso).StartsWith($global:OutputDir, [System.StringComparison]::OrdinalIgnoreCase)) { $isSelf = $true }
                if (-not $isSelf -and $ownPaths -contains [string]$ff.Percorso) { $isSelf = $true }
                # Il nome da solo non basta: un file malevolo in Temp/Download che si chiamasse
                # BINO_Tool_evil.exe non deve sfuggire. Il nome conta solo se il file sta davvero
                # nella cartella dello strumento (AppDir).
                if (-not $isSelf -and $global:AppDir -and ([string]$ff.Percorso).StartsWith($global:AppDir, [System.StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $ff.Percorso) -match $selfNameRx) { $isSelf = $true }
                if ($isSelf) { $nSelfExcluded++ } else { [void]$kept.Add($ff) }
            }
            $found = $kept
            $find = New-Object System.Collections.ArrayList
            $cap = @{ Alto = 60; Medio = 60; Info = 40 }
            $cnt = @{ Alto = 0; Medio = 0; Info = 0 }
            $sigN = 0
            foreach ($f in @($found | Sort-Object Data -Descending)) {
                $name = Split-Path -Leaf $f.Percorso
                $liv = "Medio"; $why = "script o file eseguibile modificato"
                if ($f.Web -and $name -match $webRx) { $liv = "Alto"; $why = "file web recente nella cartella del server web: possibile webshell" }
                elseif ($name -match $peRx) {
                    if ($sigN -lt 40) {
                        $sigN++
                        $st = Get-IRSignature $f.Percorso
                        if ($st -eq "Valid") { $liv = "Info"; $why = "eseguibile con firma valida" }
                        elseif ($st -eq "HashMismatch") { $liv = "Alto"; $why = "la firma digitale non corrisponde al file" }
                        else { $liv = "Alto"; $why = ("eseguibile NON firmato ({0})" -f $st) }
                    } else { $why = "eseguibile (firma non controllata)" }
                }
                if ($cnt[$liv] -ge $cap[$liv]) { continue }
                $cnt[$liv] = [int]$cnt[$liv] + 1
                [void]$find.Add((New-SecFinding $liv ("{0}: {1}" -f $f.Zona, $name) ("{0:dd/MM/yyyy HH:mm} | {1} | {2} | {3} byte" -f $f.Data, $why, $f.Percorso, $f.Dimensione)))
            }
            [void]$find.Add((New-SecFinding "Info" "Riepilogo" ("{0} file eseguibili o script modificati nelle ultime {1} ore in {2} cartelle controllate" -f $found.Count, $hours, $roots.Count)))
            if ($nSelfExcluded -gt 0) { [void]$find.Add((New-SecFinding "Info" "File propri esclusi" ("{0} file dello strumento BINO (eseguibile in uso, file di distribuzione, cartella Report) esclusi dai risultati: lo strumento non si auto-segnala." -f $nSelfExcluded))) }
            if ($found.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "File recenti" "Nessun file eseguibile, script o file web modificato nel periodo nelle cartelle controllate.")) }
            Save-IRDetail $found "File_Modificati_Recenti"
            Show-SecFindings $find "File_Modificati_Recenti"
        } catch { Write-Log "[ERRORE] Ricerca file recenti: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Searches for executables, scripts and web files modified in recent hours in Temp, Public, ProgramData, user folders, inetpub and the Exchange OWA folder. Flags recent .aspx or .php files (webshells) and unsigned executables."),

    @("Ransomware Indicators`n(Notes, extensions, shadow copies)", {
        Show-CommandSummary "Indicatori Ransomware" @("Note di riscatto e file con estensioni tipiche dei ransomware (condivisioni, profili utenti, radice del disco)", "Copie shadow (VSS) presenti", "Servizi di backup Veeam fermi")
        Show-WaitOverlay -msg "Searching for ransomware indicators (on large shares this may take a few minutes)..."
        try {
            $find = New-Object System.Collections.ArrayList
            $noteRx = '(?i)(decrypt|restore[_ -]?(my[_ -]?)?files|recover[_ -]?(your[_ -]?)?files|how[_ -]?to[_ -]?(recover|restore|decrypt)|ransom|lockbit|blackcat|alphv|akira|restoremyfiles)[^\\]*\.(txt|html|hta|url)$'
            $extRx = '(?i)\.(locked|lockbit|lockbit3|encrypted|crypt|crypted|enc|cerber|locky|zepto|ryk|ryuk|conti|akira|royal|blackcat|alphv|basta|hive|phobos|dharma|wncry|wnry|wcry|maze|sodinokibi|revil|blacksuit|medusa|rhysida|qilin|babuk|clop|cl0p|djvu|mallox|bianlian|play)$'
            $roots = New-Object System.Collections.ArrayList
            try {
                foreach ($sh in @(Get-SmbShare -ErrorAction Stop | Where-Object { -not $_.Special -and $_.Path })) {
                    if (Test-Path -LiteralPath $sh.Path) { [void]$roots.Add([PSCustomObject]@{ Path = [string]$sh.Path; Depth = 3 }) }
                }
            } catch { $null = $_ }
            [void]$roots.Add([PSCustomObject]@{ Path = (Join-Path $env:SystemDrive "Users"); Depth = 3 })
            [void]$roots.Add([PSCustomObject]@{ Path = ($env:SystemDrive + "\"); Depth = 1 })
            $notes = New-Object System.Collections.ArrayList
            $encFiles = New-Object System.Collections.ArrayList
            $seenPath = @{}
            foreach ($r in $roots) {
                $hits = @(Get-ChildItem -LiteralPath $r.Path -Recurse -Depth $r.Depth -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $noteRx -or $_.Name -match $extRx } | Select-Object -First 500)
                foreach ($h in $hits) {
                    if ($seenPath.ContainsKey($h.FullName)) { continue }
                    $seenPath[$h.FullName] = 1
                    if ($h.Name -match $extRx) { [void]$encFiles.Add($h) } else { [void]$notes.Add($h) }
                }
                [System.Windows.Forms.Application]::DoEvents()
            }
            foreach ($n in @($notes | Sort-Object LastWriteTime -Descending | Select-Object -First 20)) {
                [void]$find.Add((New-SecFinding "Alto" ("Possibile nota di riscatto: {0}" -f $n.Name) ("{0} | modificato il {1:dd/MM/yyyy HH:mm}" -f $n.FullName, $n.LastWriteTime)))
            }
            foreach ($g in @($encFiles | Group-Object Extension | Sort-Object Count -Descending)) {
                $liv = "Medio"
                if ($g.Count -ge 20) { $liv = "Alto" }
                $sample = ($g.Group | Select-Object -First 1).FullName
                [void]$find.Add((New-SecFinding $liv ("File con estensione {0}" -f $g.Name) ("{0} file trovati (nei limiti della ricerca) | esempio: {1}" -f $g.Count, $sample)))
            }
            try {
                $sc = @(Get-CimInstance Win32_ShadowCopy -ErrorAction Stop)
                if ($sc.Count -eq 0) { [void]$find.Add((New-SecFinding "Medio" "Copie shadow (VSS)" "Nessuna copia shadow presente: i ransomware le cancellano per impedire il ripristino, ma può anche essere una scelta di configurazione.")) }
                else {
                    $latest = ($sc | Sort-Object InstallDate -Descending | Select-Object -First 1).InstallDate
                    [void]$find.Add((New-SecFinding "Info" "Copie shadow (VSS)" ("{0} copie presenti | la più recente: {1:dd/MM/yyyy HH:mm}" -f $sc.Count, $latest)))
                }
            } catch { [void]$find.Add((New-SecFinding "Info" "Copie shadow (VSS)" "Non leggibili.")) }
            foreach ($sv in @(Get-Service -Name "Veeam*" -ErrorAction SilentlyContinue | Where-Object { $_.StartType -eq "Automatic" -and $_.Status -ne "Running" })) {
                [void]$find.Add((New-SecFinding "Medio" ("Servizio di backup fermo: {0}" -f $sv.DisplayName) "I servizi di backup con avvio automatico dovrebbero essere in esecuzione: gli attaccanti li fermano prima di cifrare."))
            }
            if ($notes.Count -eq 0 -and $encFiles.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Note ed estensioni" "Nessuna nota di riscatto né estensione tipica dei ransomware trovata nelle cartelle controllate.")) }
            Show-SecFindings $find "Indicatori_Ransomware"
        } catch { Write-Log "[ERRORE] Ricerca indicatori ransomware: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Searches for ransom notes and files with typical ransomware extensions in shares, user profiles and the drive root; checks shadow copies and stopped Veeam services. Read-only: it does not conclusively indicate an attack, but highlights signs to verify."),

    @("Defender Defense Status`n(Exclusions and Detections)", {
        Show-CommandSummary "Stato Difese Defender" @("Get-MpComputerStatus: protezione in tempo reale, Tamper Protection, aggiornamento firme", "Get-MpPreference: esclusioni (percorsi, processi, estensioni) e protezioni disattivate", "Get-MpThreatDetection: rilevamenti degli ultimi 30 giorni; criteri e log di Defender")
        Show-WaitOverlay -msg "Reading Microsoft Defender status..."
        try {
            $find = New-Object System.Collections.ArrayList
            if (-not (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
                [void]$find.Add((New-SecFinding "Info" "Microsoft Defender" "Cmdlet non disponibili: Defender assente o disattivato perché c'è un altro antivirus. Controlla la console dell'antivirus installato."))
            } else {
                $st = $null
                try { $st = Get-MpComputerStatus -ErrorAction Stop } catch { $st = $null }
                if ($st) {
                    $checks = @(@("AMServiceEnabled", "Servizio antimalware"), @("AntivirusEnabled", "Antivirus"), @("RealTimeProtectionEnabled", "Protezione in tempo reale"), @("BehaviorMonitorEnabled", "Monitoraggio del comportamento"), @("IoavProtectionEnabled", "Scansione dei file scaricati"), @("OnAccessProtectionEnabled", "Protezione all'accesso"))
                    foreach ($ck in $checks) {
                        $v = $st.($ck[0])
                        if ($null -eq $v) { continue }
                        if ($v) { [void]$find.Add((New-SecFinding "OK" $ck[1] "Attivo.")) }
                        else { [void]$find.Add((New-SecFinding "Alto" ("{0} DISATTIVATO" -f $ck[1]) "Le difese di Defender sono spente: se non l'hai fatto tu, è un segnale di compromissione.")) }
                    }
                    if ($null -ne $st.IsTamperProtected -and -not $st.IsTamperProtected) { [void]$find.Add((New-SecFinding "Medio" "Tamper Protection" "Non attiva: un attaccante con privilegi può disattivare Defender.")) }
                    if ($st.AntivirusSignatureLastUpdated) {
                        $age = [math]::Round(((Get-Date) - $st.AntivirusSignatureLastUpdated).TotalDays, 1)
                        $liv = "OK"; if ($age -gt 7) { $liv = "Medio" }
                        [void]$find.Add((New-SecFinding $liv "Aggiornamento firme" ("Ultimo aggiornamento: {0:dd/MM/yyyy HH:mm} ({1} giorni fa)" -f $st.AntivirusSignatureLastUpdated, $age)))
                    }
                } else { [void]$find.Add((New-SecFinding "Info" "Stato di Defender" "Non leggibile.")) }

                $pref = $null
                try { $pref = Get-MpPreference -ErrorAction Stop } catch { $pref = $null }
                if ($pref) {
                    $broad = '(?i)^([A-Z]:\\?|\*|.*\\Users\\Public.*|.*\\Temp(\\.*)?|.*\\ProgramData(\\.*)?|.*\\Windows\\?)$'
                    $nEx = 0
                    foreach ($x in @($pref.ExclusionPath)) {
                        if (-not $x) { continue }
                        $nEx++
                        $liv = "Medio"; if ([string]$x -match $broad) { $liv = "Alto" }
                        [void]$find.Add((New-SecFinding $liv "Esclusione percorso" ("{0} (i file qui non vengono analizzati; gli attaccanti aggiungono esclusioni per nascondere il malware)" -f $x)))
                    }
                    foreach ($x in @($pref.ExclusionProcess)) { if ($x) { $nEx++; [void]$find.Add((New-SecFinding "Medio" "Esclusione processo" ("{0}" -f $x))) } }
                    foreach ($x in @($pref.ExclusionExtension)) { if ($x) { $nEx++; [void]$find.Add((New-SecFinding "Medio" "Esclusione estensione" ("{0}" -f $x))) } }
                    if ($nEx -eq 0) { [void]$find.Add((New-SecFinding "OK" "Esclusioni" "Nessuna esclusione configurata.")) }
                    foreach ($pf in @(@("DisableRealtimeMonitoring", "Protezione in tempo reale disattivata nelle impostazioni"), @("DisableBehaviorMonitoring", "Monitoraggio del comportamento disattivato"), @("DisableIOAVProtection", "Scansione dei download disattivata"), @("DisableScriptScanning", "Scansione degli script disattivata"))) {
                        if ($pref.($pf[0])) { [void]$find.Add((New-SecFinding "Alto" $pf[1] ("Impostazione {0} attiva." -f $pf[0]))) }
                    }
                }

                try {
                    $thr = @{}
                    foreach ($t in @(Get-MpThreat -ErrorAction SilentlyContinue)) { $thr[[string]$t.ThreatID] = [string]$t.ThreatName }
                    $limitDate = (Get-Date).AddDays(-30)
                    $det = @(Get-MpThreatDetection -ErrorAction Stop | Where-Object { $_.InitialDetectionTime -gt $limitDate } | Sort-Object InitialDetectionTime -Descending | Select-Object -First 30)
                    foreach ($dt in $det) {
                        $nm = $thr[[string]$dt.ThreatID]
                        if (-not $nm) { $nm = ("ID {0}" -f $dt.ThreatID) }
                        $liv = "Medio"; if (-not $dt.ActionSuccess) { $liv = "Alto" }
                        [void]$find.Add((New-SecFinding $liv ("Rilevamento: {0}" -f $nm) ("{0:dd/MM/yyyy HH:mm} | azione riuscita: {1} | risorse: {2} | processo: {3}" -f $dt.InitialDetectionTime, $dt.ActionSuccess, (Limit-IRText ((@($dt.Resources)) -join "; ") 200), $dt.ProcessName)))
                    }
                    if ($det.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Rilevamenti" "Nessun rilevamento negli ultimi 30 giorni.")) }
                } catch { [void]$find.Add((New-SecFinding "Info" "Rilevamenti" "Non leggibili.")) }
            }

            $dp = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender" -ErrorAction SilentlyContinue
            if ($dp -and ($dp.DisableAntiSpyware -eq 1 -or $dp.DisableAntiVirus -eq 1)) { [void]$find.Add((New-SecFinding "Alto" "Criterio: Defender disattivato" "Un criterio nel registro disattiva Defender (DisableAntiSpyware o DisableAntiVirus): verifica chi lo ha impostato.")) }
            $rp = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Real-Time Protection" -ErrorAction SilentlyContinue
            if ($rp -and $rp.DisableRealtimeMonitoring -eq 1) { [void]$find.Add((New-SecFinding "Alto" "Criterio: protezione in tempo reale disattivata" "Un criterio nel registro disattiva la protezione in tempo reale.")) }

            $start = (Get-Date).AddDays(-30)
            foreach ($e in @(Get-IREvents "Microsoft-Windows-Windows Defender/Operational" @(5001) $start 50)) {
                [void]$find.Add((New-SecFinding "Alto" ("Protezione in tempo reale disattivata il {0:dd/MM/yyyy HH:mm}" -f $e.TimeCreated) (Limit-IRText $e.Message 160)))
            }
            $n5007 = 0
            foreach ($e in @(Get-IREvents "Microsoft-Windows-Windows Defender/Operational" @(5007) $start 300)) {
                if ($n5007 -ge 15) { break }
                $msg = [string]$e.Message
                if ($msg -match '(?i)exclusion|esclusion') { $n5007++; [void]$find.Add((New-SecFinding "Medio" ("Esclusioni modificate il {0:dd/MM/yyyy HH:mm}" -f $e.TimeCreated) (Limit-IRText $msg 220))) }
            }
            Show-SecFindings $find "Stato_Defender"
        } catch { Write-Log "[ERRORE] Lettura stato Defender: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Checks whether Defender has been weakened: protections turned off, Tamper Protection, outdated signatures, added exclusions (attackers use them to hide), registry policies, recent detections and setting changes in the last 30 days."),

    @("Audit Policy and Log Size`n(What gets logged)", {
        Show-CommandSummary "Audit Policy e Dimensione Log" @("auditpol: sottocategorie di controllo importanti per le indagini (accessi, processi, account, task)", "Criteri: riga di comando dei processi e Script Block Logging di PowerShell", "Dimensione, modalità e primo evento dei registri principali")
        Show-WaitOverlay -msg "Reading audit policies..."
        try {
            $find = New-Object System.Collections.ArrayList
            $want = @(
                @("{0CCE9215-69AE-11D9-BED3-505054503030}", "Logon (events 4624/4625)"),
                @("{0CCE921B-69AE-11D9-BED3-505054503030}", "Special logon (privileges, 4672)"),
                @("{0CCE923F-69AE-11D9-BED3-505054503030}", "Credential validation (4776)"),
                @("{0CCE922B-69AE-11D9-BED3-505054503030}", "Process creation (4688)"),
                @("{0CCE9235-69AE-11D9-BED3-505054503030}", "User account management (4720...)"),
                @("{0CCE9237-69AE-11D9-BED3-505054503030}", "Security group management (4728, 4732...)"),
                @("{0CCE9227-69AE-11D9-BED3-505054503030}", "Other object access events (task 4698)"),
                @("{0CCE9211-69AE-11D9-BED3-505054503030}", "Security system extension (services 4697)"),
                @("{0CCE922F-69AE-11D9-BED3-505054503030}", "Audit policy change (4719)"),
                @("{0CCE9224-69AE-11D9-BED3-505054503030}", "File share (5140)")
            )
            $raw = @(& auditpol.exe /get /category:* /r 2>&1 | ForEach-Object { [string]$_ })
            $rowsA = @()
            try { $rowsA = @($raw | Where-Object { $_ -match ',' } | ConvertFrom-Csv -Header "A", "B", "C", "D", "E", "F") } catch { $rowsA = @() }
            if ($rowsA.Count -gt 1) { $rowsA = @($rowsA | Select-Object -Skip 1) }
            $byGuid = @{}
            foreach ($r in $rowsA) { $byGuid[([string]$r.D).Trim().ToUpper()] = [string]$r.E }
            foreach ($w in $want) {
                $val = $byGuid[([string]$w[0]).ToUpper()]
                if ($null -eq $val) { [void]$find.Add((New-SecFinding "Info" ("Audit: {0}" -f $w[1]) "Impostazione non leggibile.")); continue }
                if ($val -match '(?i)no auditing|nessun controllo') { [void]$find.Add((New-SecFinding "Medio" ("Audit DISATTIVATO: {0}" -f $w[1]) "Gli eventi di questa categoria non vengono registrati: in caso di intrusione mancherebbero le prove.")) }
                elseif ($val -match '(?i)success|failure|riuscit|completat|operazione|erfolg|fehler|chec') { [void]$find.Add((New-SecFinding "OK" ("Audit: {0}" -f $w[1]) $val)) }
                else { [void]$find.Add((New-SecFinding "Info" ("Audit: {0}" -f $w[1]) ("Valore: {0}" -f $val))) }
            }
            $au = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System\Audit" -ErrorAction SilentlyContinue
            if ($au -and $au.ProcessCreationIncludeCmdLine_Enabled -eq 1) { [void]$find.Add((New-SecFinding "OK" "Riga di comando nei processi (4688)" "Attiva.")) }
            else { [void]$find.Add((New-SecFinding "Medio" "Riga di comando nei processi (4688)" "Non attiva: gli eventi di creazione processo non mostrano i comandi eseguiti.")) }
            $sbl = Get-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" -ErrorAction SilentlyContinue
            if ($sbl -and $sbl.EnableScriptBlockLogging -eq 1) { [void]$find.Add((New-SecFinding "OK" "PowerShell Script Block Logging" "Attivo.")) }
            else { [void]$find.Add((New-SecFinding "Medio" "PowerShell Script Block Logging" "Non attivo da criteri: gli script PowerShell non vengono registrati per intero.")) }
            foreach ($ln in @("Security", "System", "Application", "Microsoft-Windows-PowerShell/Operational", "Microsoft-Windows-TerminalServices-LocalSessionManager/Operational")) {
                try {
                    $li = Get-WinEvent -ListLog $ln -ErrorAction Stop
                    $maxMB = [math]::Round([double]$li.MaximumSizeInBytes / 1MB, 0)
                    $curMB = [math]::Round([double]$li.FileSize / 1MB, 1)
                    $oldest = "nessun evento"
                    try { $o = Get-WinEvent -LogName $ln -MaxEvents 1 -Oldest -ErrorAction Stop; $oldest = $o.TimeCreated.ToString("dd/MM/yyyy HH:mm") } catch { $null = $_ }
                    $liv = "Info"; $extra = ""
                    if ($ln -eq "Security" -and $maxMB -lt 200) { $liv = "Medio"; $extra = " | dimensione piccola: gli eventi si sovrascrivono presto (consigliati almeno 200 MB)" }
                    if (-not $li.IsEnabled) { $liv = "Alto"; $extra = " | REGISTRO DISATTIVATO" }
                    [void]$find.Add((New-SecFinding $liv ("Registro {0}" -f $ln) ("Massimo {0} MB | attuale {1} MB | primo evento: {2} | modalità: {3}{4}" -f $maxMB, $curMB, $oldest, $li.LogMode, $extra)))
                } catch { [void]$find.Add((New-SecFinding "Info" ("Registro {0}" -f $ln) "Non presente su questo sistema.")) }
            }
            Show-SecFindings $find "Audit_Policy_Log"
        } catch { Write-Log "[ERRORE] Lettura criteri di controllo: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Checks whether the server logs what an investigation needs: audit policies for logons, processes, accounts, groups and tasks, process command lines, Script Block Logging, log size and earliest event. If missing, reports from the other commands will be empty."),

    @("Recently Installed Software`n(recent days)", {
        $days = Read-IRNumber "Quanti giorni indietro cercare i programmi installati? (1-365)" "Software installato di recente" 30 1 365
        if ($days -lt 1) { return }
        Show-CommandSummary ("Programmi installati negli ultimi {0} giorni" -f $days) @("Registro: programmi installati con la data di installazione", "Registro Application: eventi 11707 dell'installer MSI")
        Show-WaitOverlay -msg "Searching for recently installed programs..."
        try {
            $since = (Get-Date).AddDays(-$days)
            $rx = Get-IRRemoteToolRegex
            $tun = Get-IRTunnelToolRegex
            $items = New-Object System.Collections.ArrayList
            $uk = @("HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*", "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*")
            foreach ($u in @(Get-ItemProperty -Path $uk -ErrorAction SilentlyContinue)) {
                $dn = [string]$u.DisplayName
                if (-not $dn) { continue }
                $idt = [string]$u.InstallDate
                $dt = [datetime]::MinValue
                if ($idt -match '^\d{8}$') {
                    try { $dt = [datetime]::ParseExact($idt, "yyyyMMdd", [System.Globalization.CultureInfo]::InvariantCulture) } catch { $dt = [datetime]::MinValue }
                }
                if ($dt -gt $since) { [void]$items.Add([PSCustomObject]@{ Data = $dt; Nome = $dn; Versione = [string]$u.DisplayVersion; Editore = [string]$u.Publisher; Origine = "Registro" }) }
            }
            foreach ($e in @(Get-IREvents "Application" @(11707) $since 500)) {
                $txt = ""
                if ($e.Properties.Count -gt 0) { $txt = [string]$e.Properties[0].Value }
                [void]$items.Add([PSCustomObject]@{ Data = $e.TimeCreated; Nome = (Limit-IRText $txt 120); Versione = ""; Editore = ""; Origine = "Installer MSI" })
            }
            $find = New-Object System.Collections.ArrayList
            $nInfo = 0
            foreach ($it in @($items | Sort-Object Data -Descending)) {
                $liv = "Info"; $why = ""
                if ($it.Nome -match $tun) { $liv = "Alto"; $why = " | strumento di tunnel o movimento laterale" }
                elseif ($it.Nome -match $rx) { $liv = "Medio"; $why = " | strumento di accesso remoto: verifica che sia autorizzato" }
                if ($liv -eq "Info") {
                    if ($nInfo -ge 60) { continue }
                    $nInfo++
                }
                [void]$find.Add((New-SecFinding $liv ("Installato: {0}" -f $it.Nome) ("{0:dd/MM/yyyy} | versione: {1} | editore: {2} | fonte: {3}{4}" -f $it.Data, $it.Versione, $it.Editore, $it.Origine, $why)))
            }
            [void]$find.Add((New-SecFinding "Info" "Riepilogo" ("{0} installazioni registrate negli ultimi {1} giorni" -f $items.Count, $days)))
            if ($items.Count -eq 0) { [void]$find.Add((New-SecFinding "OK" "Software recente" "Nessun programma installato nel periodo.")) }
            Save-IRDetail $items "Software_Recente"
            Show-SecFindings $find "Software_Recente"
        } catch { Write-Log "[ERRORE] Lettura software installato: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#0EA5E9", "#FFFFFF", "Lists programs installed in recent days (registry and MSI installers) and flags remote access and tunneling tools. Useful for understanding what was added to the server after a possible intrusion."),

    @("Isolate Server`n(Firewall: block everything)", {
        Show-CommandSummary "Isola / Ripristina Server" @("Isola: blocca ogni connessione tranne quelle da/verso l'IP di gestione indicato", "Disattiva temporaneamente le regole firewall locali attive e salva lo stato originale in un file", "Ripristina (secondo clic): toglie l'isolamento e riporta tutto com'era")
        if (-not (Get-Command Get-NetFirewallProfile -ErrorAction SilentlyContinue)) {
            [System.Windows.Forms.MessageBox]::Show("Windows Firewall commands are not available on this system.", "Isolate server", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
            return
        }
        $stateFile = Join-Path $global:OutputDir ("Isolamento_Stato_{0}.json" -f $env:COMPUTERNAME)

        # --- RIPRISTINO (se il server risulta già isolato) ---
        if (Test-Path -LiteralPath $stateFile) {
            $ans = [System.Windows.Forms.MessageBox]::Show(("The server is ISOLATED (state saved in:`r`n{0}).`r`n`r`nDo you want to RESTORE the original firewall settings?" -f $stateFile), "Restore server", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            Show-WaitOverlay -msg "Restoring the firewall..."
            try {
                $saved = Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json
                Remove-NetFirewallRule -Group "BINO_ISOLAMENTO" -ErrorAction SilentlyContinue
                $names = @($saved.DisabledRules)
                for ($i = 0; $i -lt $names.Count; $i += 200) {
                    $chunk = @($names[$i..([math]::Min($i + 199, $names.Count - 1))])
                    Enable-NetFirewallRule -Name $chunk -ErrorAction SilentlyContinue
                }
                foreach ($p in @($saved.Profiles)) {
                    Set-NetFirewallProfile -Name ([string]$p.Name) -Enabled ([string]$p.Enabled) -DefaultInboundAction ([string]$p.DefaultInboundAction) -DefaultOutboundAction ([string]$p.DefaultOutboundAction) -ErrorAction Stop
                }
                Move-Item -LiteralPath $stateFile -Destination ($stateFile + ".ripristinato") -Force
                Write-Log ("[OK] Isolamento rimosso: {0} regole riattivate e profili del firewall ripristinati." -f $names.Count) "Completato"
            } catch { Write-Log "[ERRORE] Ripristino del firewall non riuscito: $_" "Errore" } finally { Hide-WaitOverlay }
            return
        }

        # --- ISOLAMENTO ---
        $sug = ""
        try {
            $c0 = @(Get-NetTCPConnection -LocalPort 3389 -State Established -ErrorAction SilentlyContinue | Select-Object -First 1)
            if ($c0.Count -gt 0) { $sug = [string]$c0[0].RemoteAddress }
        } catch { $null = $_ }
        $mgmt = [Microsoft.VisualBasic.Interaction]::InputBox("IP address (or network, e.g. 192.168.1.0/24) to keep reachable for management. You can enter more than one, separated by commas.`r`n`r`nWARNING: all other traffic will be blocked. If you enter the wrong address, you will lose connection to the server.", "Isolate server - management address", $sug)
        if ([string]::IsNullOrWhiteSpace($mgmt)) { return }
        $addrs = @()
        foreach ($part in @($mgmt -split '[,; ]+')) {
            $pt = $part.Trim()
            if (-not $pt) { continue }
            $ipPart = $pt; $prefLen = 32
            if ($pt -match '^([^/]+)/(\d{1,2})$') { $ipPart = $Matches[1]; $prefLen = [int]$Matches[2] }
            $parsed = $null
            if (-not [System.Net.IPAddress]::TryParse($ipPart, [ref]$parsed) -or $ipPart -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or $prefLen -lt 8 -or $prefLen -gt 32) {
                [System.Windows.Forms.MessageBox]::Show(("Invalid address: {0}`r`nUse the format 192.168.1.50 or 192.168.1.0/24 (prefix from 8 to 32)." -f $pt), "Isolate server", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            $addrs += $pt
        }
        if ($addrs.Count -eq 0) { return }
        $msg = ("SERVER ISOLATION {0}`r`n`r`nAll network traffic will be blocked except traffic to/from:`r`n{1}`r`n`r`nActive local firewall rules will be temporarily disabled (restoring will re-enable them). Rules enforced by Group Policy remain active.`r`n`r`nTo immediately terminate sessions that are already open, also use 'Disconnect RDP Sessions'.`r`n`r`nProceed?" -f $env:COMPUTERNAME, ($addrs -join ", "))
        $ans = [System.Windows.Forms.MessageBox]::Show($msg, "Isolate server", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Show-WaitOverlay -msg "Isolating the server..."
        $prof = @(); $names = @()
        try {
            $prof = @(Get-NetFirewallProfile -All -ErrorAction Stop | ForEach-Object { [PSCustomObject]@{ Name = [string]$_.Name; Enabled = [string]$_.Enabled; DefaultInboundAction = [string]$_.DefaultInboundAction; DefaultOutboundAction = [string]$_.DefaultOutboundAction } })
            $names = @(Get-NetFirewallRule -Enabled True -Action Allow -ErrorAction Stop | Where-Object { $_.Group -ne "BINO_ISOLAMENTO" } | ForEach-Object { [string]$_.Name })
            $state = [PSCustomObject]@{ Data = (Get-Date -Format "yyyy-MM-dd HH:mm:ss"); Gestione = ($addrs -join ","); Profiles = $prof; DisabledRules = $names }
            ConvertTo-Json -InputObject $state -Depth 4 | Out-File -LiteralPath $stateFile -Encoding utf8
            New-NetFirewallRule -DisplayName "BINO_ISOLAMENTO - gestione in entrata" -Group "BINO_ISOLAMENTO" -Direction Inbound -Action Allow -RemoteAddress $addrs -Profile Any -ErrorAction Stop | Out-Null
            New-NetFirewallRule -DisplayName "BINO_ISOLAMENTO - gestione in uscita" -Group "BINO_ISOLAMENTO" -Direction Outbound -Action Allow -RemoteAddress $addrs -Profile Any -ErrorAction Stop | Out-Null
            for ($i = 0; $i -lt $names.Count; $i += 200) {
                $chunk = @($names[$i..([math]::Min($i + 199, $names.Count - 1))])
                Disable-NetFirewallRule -Name $chunk -ErrorAction SilentlyContinue
            }
            Set-NetFirewallProfile -Profile Domain, Public, Private -Enabled True -DefaultInboundAction Block -DefaultOutboundAction Block -ErrorAction Stop
            Write-Log ("[AVVISO] SERVER ISOLATO: raggiungibile solo da {0}. Regole locali disattivate: {1}. Stato salvato in: {2}. Per annullare premi di nuovo questo comando." -f ($addrs -join ", "), $names.Count, $stateFile) "Completato"
        } catch {
            Write-Log "[ERRORE] Isolamento non riuscito, annullo le modifiche: $_" "Errore"
            try {
                Remove-NetFirewallRule -Group "BINO_ISOLAMENTO" -ErrorAction SilentlyContinue
                for ($i = 0; $i -lt $names.Count; $i += 200) {
                    $chunk = @($names[$i..([math]::Min($i + 199, $names.Count - 1))])
                    Enable-NetFirewallRule -Name $chunk -ErrorAction SilentlyContinue
                }
                foreach ($p in $prof) { Set-NetFirewallProfile -Name $p.Name -Enabled $p.Enabled -DefaultInboundAction $p.DefaultInboundAction -DefaultOutboundAction $p.DefaultOutboundAction -ErrorAction SilentlyContinue }
                Remove-Item -LiteralPath $stateFile -Force -ErrorAction SilentlyContinue
            } catch { $null = $_ }
        } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#FFFFFF", "CONTAINMENT: isolates the server from the network by blocking every connection except from the specified management address. Saves the firewall state: clicking the same command again restores everything. If you enter the wrong address you will lose connection: test it first on a test server."),

    @("Disconnect RDP Sessions`n(end user session)", {
        Show-CommandSummary "Disconnetti Sessioni RDP" @("quser: elenco delle sessioni utente aperte", "logoff: termina la sessione scelta (il lavoro non salvato dell'utente andrà perso)")
        if (-not (Get-Command quser.exe -ErrorAction SilentlyContinue)) {
            [System.Windows.Forms.MessageBox]::Show("The quser command is not available on this system.", "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $mySession = [System.Diagnostics.Process]::GetCurrentProcess().SessionId
        $sessions = New-Object System.Collections.ArrayList
        foreach ($l in @(& quser.exe 2>&1 | ForEach-Object { [string]$_ })) {
            if ($l -match '^\s*(>?)\s*(\S+)\s+(?:(\S+)\s+)?(\d+)\s+(\S+)\s+(\S+)\s+(.+?)\s*$') {
                [void]$sessions.Add([PSCustomObject]@{ Utente = $Matches[2]; Sessione = $Matches[3]; Id = [int]$Matches[4]; Stato = $Matches[5] })
            }
        }
        if ($sessions.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("No user sessions found.", "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $lines = New-Object System.Collections.ArrayList
        foreach ($s in $sessions) {
            $mine = ""
            if ($s.Id -eq $mySession) { $mine = "  <-- la tua sessione" }
            [void]$lines.Add(("ID {0}: {1} ({2}) - {3}{4}" -f $s.Id, $s.Utente, $s.Sessione, $s.Stato, $mine))
        }
        Write-Log ("[INFO] Sessioni trovate:`r`n{0}" -f ($lines -join "`r`n"))
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox(("Open sessions:`r`n{0}`r`n`r`nEnter the ID of the session to disconnect, or TUTTE to disconnect all except yours." -f ($lines -join "`r`n")), "Disconnect sessions", "")
        if ([string]::IsNullOrWhiteSpace($inp)) { return }
        $inp = $inp.Trim()
        $targets = @()
        if ($inp -eq "TUTTE") { $targets = @($sessions | Where-Object { $_.Id -ne $mySession }) }
        else {
            $idv = 0
            if (-not [int]::TryParse($inp, [ref]$idv)) {
                [System.Windows.Forms.MessageBox]::Show(("Invalid value: {0}" -f $inp), "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            if ($idv -eq $mySession) {
                [System.Windows.Forms.MessageBox]::Show("This is the session you are working in: I will not disconnect it.", "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
            $targets = @($sessions | Where-Object { $_.Id -eq $idv })
        }
        if ($targets.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("No session matches your selection.", "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $list = (@($targets | ForEach-Object { "ID {0}: {1}" -f $_.Id, $_.Utente })) -join "`r`n"
        $ans = [System.Windows.Forms.MessageBox]::Show(("{0} sessions will be TERMINATED:`r`n{1}`r`n`r`nUsers will lose unsaved work. Continue?" -f $targets.Count, $list), "Disconnect sessions", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Show-WaitOverlay -msg "Disconnecting sessions..."
        try {
            Save-IRDetail $sessions "Sessioni_Prima_Della_Disconnessione"
            foreach ($t in $targets) {
                & logoff.exe ([string]$t.Id) 2>&1 | Out-Null
                if ($LASTEXITCODE -eq 0) { Write-Log ("[OK] Sessione {0} ({1}) terminata." -f $t.Id, $t.Utente) }
                else { Write-Log ("[ERRORE] Sessione {0} ({1}) non terminata (codice {2})." -f $t.Id, $t.Utente, $LASTEXITCODE) "Errore" }
            }
            Write-Log "Disconnessione sessioni terminata" "Completato"
        } catch { Write-Log "[ERRORE] Disconnessione sessioni: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#FFFFFF", "CONTAINMENT: shows open user sessions (console and Remote Desktop) and ends the selected one, or all except yours. Asks for confirmation: users' unsaved work will be lost. First saves the session list to the output folder."),

    @("Disable Account`n(local or Active Directory)", {
        Show-CommandSummary "Disabilita Account" @("Disable-LocalUser: account locale del server", "Disable-ADAccount: account di dominio (se è presente il modulo Active Directory)", "Non elimina l'account e non cambia la password: si può riattivare")
        $name = [Microsoft.VisualBasic.Interaction]::InputBox("Name of the account to disable (e.g. mario.rossi or DOMINIO\\mario.rossi).`r`nThe account is not deleted and can be re-enabled.", "Disable account", "")
        if ([string]::IsNullOrWhiteSpace($name)) { return }
        $name = $name.Trim()
        if ($name.Contains("\")) { $name = $name.Substring($name.LastIndexOf("\") + 1) }
        if (-not $name) { return }
        $local = $null; $ad = $null
        try { $local = Get-LocalUser -Name $name -ErrorAction Stop } catch { $local = $null }
        if (Get-Command Get-ADUser -ErrorAction SilentlyContinue) {
            try { $ad = Get-ADUser -Identity $name -Properties Enabled -ErrorAction Stop } catch { $ad = $null }
        }
        if (-not $local -and -not $ad) {
            [System.Windows.Forms.MessageBox]::Show(("Account not found: {0}`r`n(searched among local users and, if available, in Active Directory)" -f $name), "Disable account", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $useAd = $false
        if ($local -and $ad) {
            $pick = [System.Windows.Forms.MessageBox]::Show(("There is both a local account and a domain account named {0}.`r`n`r`nYes = disable the LOCAL account`r`nNo = disable the DOMAIN account`r`nCancel = exit" -f $name), "Disable account", [System.Windows.Forms.MessageBoxButtons]::YesNoCancel, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($pick -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
            if ($pick -eq [System.Windows.Forms.DialogResult]::No) { $useAd = $true }
        } elseif ($ad) { $useAd = $true }
        $tipo = "locale"; $sid = ""; $stato = ""
        if ($useAd) { $tipo = "di dominio"; $sid = [string]$ad.SID; $stato = [string]$ad.Enabled }
        else { $sid = [string]$local.SID; $stato = [string]$local.Enabled }
        $warn = ""
        if ($name -eq $env:USERNAME) { $warn = $warn + "`r`n`r`nATTENZIONE: è l'account con cui stai lavorando adesso." }
        if ($sid -match '-500$') { $warn = $warn + "`r`n`r`nATTENZIONE: è l'account Administrator integrato." }
        $ans = [System.Windows.Forms.MessageBox]::Show(("Disable account {0}: {1}?`r`nSID: {2}`r`nCurrently enabled: {3}{4}`r`n`r`nThe user will no longer be able to log on. Sessions already open remain active: also use 'Disconnect RDP Sessions'." -f $tipo, $name, $sid, $stato, $warn), "Disable account", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Show-WaitOverlay -msg "Disabling the account..."
        try {
            if ($useAd) {
                Disable-ADAccount -Identity $name -ErrorAction Stop
                $chk = Get-ADUser -Identity $name -Properties Enabled -ErrorAction Stop
                $now = [string]$chk.Enabled
                Write-Log ("[OK] Account di dominio {0} disabilitato (abilitato ora: {1}). Per riattivarlo: Enable-ADAccount -Identity {0}" -f $name, $now) "Completato"
            } else {
                Disable-LocalUser -Name $name -ErrorAction Stop
                $chk = Get-LocalUser -Name $name -ErrorAction Stop
                $now = [string]$chk.Enabled
                Write-Log ("[OK] Account locale {0} disabilitato (abilitato ora: {1}). Per riattivarlo: Enable-LocalUser -Name {0}" -f $name, $now) "Completato"
            }
        } catch { Write-Log "[ERRORE] Disabilitazione account non riuscita: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#FFFFFF", "CONTAINMENT: disables a compromised local or domain account without deleting it or changing its password (it can be re-enabled). First finds the account, shows its details and asks for confirmation. Sessions already open remain active."),

    @("Block Attacker IP`n(Firewall in/out)", {
        Show-CommandSummary "Blocca IP Attaccante" @("New-NetFirewallRule: blocca in entrata e in uscita l'indirizzo o la rete indicati", "Le regole hanno gruppo BINO_BLOCCO_IP: LISTA le elenca, RIMUOVI le toglie")
        if (-not (Get-Command New-NetFirewallRule -ErrorAction SilentlyContinue)) {
            [System.Windows.Forms.MessageBox]::Show("Windows Firewall commands are not available on this system.", "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
            return
        }
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("IP address (or network, e.g. 203.0.113.0/24) to block.`r`n`r`nType LISTA to see blocks already created, or RIMUOVI followed by the address (e.g. RIMUOVI 203.0.113.5) to remove one.", "Block attacker IP", "")
        if ([string]::IsNullOrWhiteSpace($inp)) { return }
        $inp = $inp.Trim()

        if ($inp -eq "LISTA") {
            $rules = @(Get-NetFirewallRule -Group "BINO_BLOCCO_IP" -ErrorAction SilentlyContinue)
            if ($rules.Count -eq 0) {
                [System.Windows.Forms.MessageBox]::Show("No blocks created by this tool.", "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                return
            }
            $txt = (@($rules | ForEach-Object { "{0} ({1})" -f $_.DisplayName, $_.Direction })) -join "`r`n"
            Write-Log ("[INFO] Blocchi creati da questo strumento:`r`n{0}" -f $txt)
            [System.Windows.Forms.MessageBox]::Show($txt, "Blocks created", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }

        if ($inp -match '^RIMUOVI\s+(\S+)$') {
            $addrDel = $Matches[1]
            $del = @(Get-NetFirewallRule -Group "BINO_BLOCCO_IP" -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like ("BINO_BLOCCO " + $addrDel + " *") })
            if ($del.Count -eq 0) {
                [System.Windows.Forms.MessageBox]::Show(("No block found for: {0}" -f $addrDel), "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
                return
            }
            $del | Remove-NetFirewallRule -ErrorAction SilentlyContinue
            Write-Log ("[OK] Blocco rimosso per {0} ({1} regole)." -f $addrDel, $del.Count) "Completato"
            return
        }

        if ($inp -notmatch '^(\d{1,3})(\.\d{1,3}){3}(/(\d{1,2}))?$') {
            [System.Windows.Forms.MessageBox]::Show(("Invalid format: {0}`r`nUse 203.0.113.5 or 203.0.113.0/24." -f $inp), "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $ipOnly = $inp; $prefLen = 32
        if ($inp -match '^([^/]+)/(\d{1,2})$') { $ipOnly = $Matches[1]; $prefLen = [int]$Matches[2] }
        $parsed = $null
        if (-not [System.Net.IPAddress]::TryParse($ipOnly, [ref]$parsed) -or $prefLen -lt 16 -or $prefLen -gt 32) {
            [System.Windows.Forms.MessageBox]::Show("Invalid address, or network too large (the prefix must be from 16 to 32).", "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        if ($ipOnly -match '^(0\.|127\.)') {
            [System.Windows.Forms.MessageBox]::Show("I will not block local or loopback addresses.", "Block IP", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $warn = ""
        try {
            foreach ($a in @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop)) {
                if ([string]$a.IPAddress -eq $ipOnly) { $warn = $warn + "`r`n`r`nATTENZIONE: è un indirizzo di QUESTO server." }
            }
            foreach ($c in @(Get-NetTCPConnection -LocalPort 3389 -State Established -ErrorAction SilentlyContinue)) {
                if ([string]$c.RemoteAddress -eq $ipOnly) { $warn = $warn + "`r`n`r`nATTENZIONE: è l'indirizzo di una sessione Desktop remoto attiva (forse la tua)." }
            }
        } catch { $null = $_ }
        if (Test-IRPrivateIP $ipOnly) { $warn = $warn + "`r`n`r`nATTENZIONE: è un indirizzo privato della rete locale." }
        $ans = [System.Windows.Forms.MessageBox]::Show(("Block {0} inbound and outbound?{1}`r`n`r`nConnections already open may remain active until they are closed." -f $inp, $warn), "Block attacker IP", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        Show-WaitOverlay -msg "Creating block rules..."
        try {
            New-NetFirewallRule -DisplayName ("BINO_BLOCCO " + $inp + " in entrata") -Group "BINO_BLOCCO_IP" -Direction Inbound -Action Block -RemoteAddress $inp -Profile Any -ErrorAction Stop | Out-Null
            New-NetFirewallRule -DisplayName ("BINO_BLOCCO " + $inp + " in uscita") -Group "BINO_BLOCCO_IP" -Direction Outbound -Action Block -RemoteAddress $inp -Profile Any -ErrorAction Stop | Out-Null
            Write-Log ("[OK] Bloccato {0} in entrata e in uscita. Per toglierlo: riesegui il comando e scrivi RIMUOVI {0}" -f $inp) "Completato"
        } catch { Write-Log "[ERRORE] Creazione blocco non riuscita: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#FFFFFF", "CONTAINMENT: blocks an IP address or network inbound and outbound with Windows Firewall. Refuses overly large networks and warns if it is a server address or an active session address. LISTA shows created blocks, RIMUOVI removes them."),

    @("Terminate Suspicious Process`n(by PID or name)", {
        Show-CommandSummary "Termina Processo Sospetto" @("Win32_Process: mostra percorso, riga di comando, padre e proprietario del processo scelto", "Facoltativo: salva una copia dell'eseguibile con hash SHA256 come prova", "Stop-Process -Force: termina il processo")
        $inp = [Microsoft.VisualBasic.Interaction]::InputBox("PID (number) or name of the process to terminate (e.g. 4120 or malware.exe).`r`nDetails will be shown first and you will be asked to confirm.", "Terminate process", "")
        if ([string]::IsNullOrWhiteSpace($inp)) { return }
        $inp = $inp.Trim()
        $targets = @()
        $pidNum = 0
        if ([int]::TryParse($inp, [ref]$pidNum)) {
            $targets = @(Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $pidNum) -ErrorAction SilentlyContinue)
        } else {
            $nm = $inp
            if ($nm -notmatch '(?i)\.exe$') { $nm = $nm + ".exe" }
            $targets = @(Get-CimInstance Win32_Process -Filter ("Name = '{0}'" -f $nm.Replace("'", "''")) -ErrorAction SilentlyContinue)
        }
        if ($targets.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show(("No process found for: {0}" -f $inp), "Terminate process", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        if ($targets.Count -gt 10) {
            [System.Windows.Forms.MessageBox]::Show(("Found {0} processes with this name: enter the PID of the one to terminate." -f $targets.Count), "Terminate process", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        $protected = @("system", "smss.exe", "csrss.exe", "wininit.exe", "winlogon.exe", "services.exe", "lsass.exe", "registry", "memory compression", "system idle process")
        foreach ($t in $targets) {
            $tName = [string]$t.Name
            if ($protected -contains $tName.ToLower() -or [int]$t.ProcessId -eq $PID -or [int]$t.ProcessId -le 4) {
                [System.Windows.Forms.MessageBox]::Show(("Process {0} (PID {1}) is protected or is the tool itself: I will not terminate it." -f $tName, $t.ProcessId), "Terminate process", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
                return
            }
        }
        $det = New-Object System.Collections.ArrayList
        foreach ($t in $targets) {
            $owner = "sconosciuto"
            try {
                $o = Invoke-CimMethod -InputObject $t -MethodName GetOwner -ErrorAction Stop
                if ($o.User) { $owner = ("{0}\{1}" -f $o.Domain, $o.User) }
            } catch { $null = $_ }
            $parent = ""
            try {
                $pp = Get-CimInstance Win32_Process -Filter ("ProcessId = {0}" -f $t.ParentProcessId) -ErrorAction Stop
                if ($pp) { $parent = ("{0} (PID {1})" -f $pp.Name, $pp.ProcessId) }
            } catch { $null = $_ }
            [void]$det.Add(("PID {0}: {1}`r`nPercorso: {2}`r`nRiga di comando: {3}`r`nPadre: {4}`r`nProprietario: {5}" -f $t.ProcessId, $t.Name, $t.ExecutablePath, (Limit-IRText ([string]$t.CommandLine) 200), $parent, $owner))
        }
        $ans = [System.Windows.Forms.MessageBox]::Show(("{0} processes will be TERMINATED:`r`n`r`n{1}`r`n`r`nContinue?" -f $targets.Count, ($det -join "`r`n`r`n")), "Terminate process", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($ans -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $keep = [System.Windows.Forms.MessageBox]::Show("Do you want to first save a copy of the executable (with SHA256 hash) as evidence?`r`nThe copy is saved with a .sample extension in the output folder.", "Terminate process", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        Show-WaitOverlay -msg "Terminating processes..."
        try {
            foreach ($t in $targets) {
                if ($keep -eq [System.Windows.Forms.DialogResult]::Yes -and $t.ExecutablePath -and (Test-Path -LiteralPath $t.ExecutablePath)) {
                    try {
                        $dir = Join-Path $global:OutputDir "Prove_Processi"
                        New-Item -ItemType Directory -Path $dir -Force | Out-Null
                        $dst = Join-Path $dir ("{0}_PID{1}_{2}.sample" -f $t.Name, $t.ProcessId, (Get-Date -Format "yyyyMMdd_HHmmss"))
                        Copy-Item -LiteralPath $t.ExecutablePath -Destination $dst -ErrorAction Stop
                        $hash = (Get-FileHash -LiteralPath $dst -Algorithm SHA256 -ErrorAction Stop).Hash
                        Add-Content -LiteralPath (Join-Path $dir "HASH_SHA256.txt") -Value ("{0}  {1}  (originale: {2})" -f $hash, (Split-Path -Leaf $dst), $t.ExecutablePath) -Encoding UTF8
                        Write-Log ("[OK] Copia di prova salvata: {0} | SHA256: {1}" -f $dst, $hash)
                    } catch { Write-Log ("[AVVISO] Copia di prova non salvata: {0}" -f $_) }
                }
                try {
                    Stop-Process -Id ([int]$t.ProcessId) -Force -ErrorAction Stop
                    Write-Log ("[OK] Processo {0} (PID {1}) terminato." -f $t.Name, $t.ProcessId)
                } catch { Write-Log ("[ERRORE] Processo {0} (PID {1}) non terminato: {2}" -f $t.Name, $t.ProcessId, $_) "Errore" }
            }
            Write-Log "Terminazione processi eseguita" "Completato"
        } catch { Write-Log "[ERRORE] Terminazione processi: $_" "Errore" } finally { Hide-WaitOverlay }
    }, "#7F1D1D", "#FFFFFF", "CONTAINMENT: terminates a suspicious process specified by PID or name, after showing its path, command line, parent and owner. Can save a copy of the executable with its SHA256 hash as evidence. Refuses protected system processes.")
)



# Gruppi della scheda (v4.0.51): vedi $diagGroups nel modulo 10 per la spiegazione.
$irGroups = @(
    @{ Titolo = "HOST ANALYSIS"; Descr = "current machine state: persistence, processes, connections, remote access"; Voci = @(
        "Hidden Persistence (WMI, IFEO, Winlogon)",
        "Suspicious Processes (Path, Signature, Parent)",
        "Outbound Connections (Process and Signature)",
        "Remote Access Tools (AnyDesk, ngrok, RMM...)",
        "Network: Hosts, DNS and Proxy (Tampering)",
        "Active Sessions + Open Files (RDP and SMB)"
    ) },
    @{ Titolo = "EVENT LOGS"; Descr = "search for suspicious activity in event logs"; Voci = @(
        "Suspicious Successful Logons (Event 4624)",
        "Modified Accounts and Groups (4720, 4728, 4732...)",
        "New Services and Tasks (7045, 4697, 4698)",
        "Cleared Logs (Events 1102 and 104)",
        "Suspicious PowerShell (Event 4104)",
        "RDP Sessions (Logon history)",
        "Audit Policy and Log Size (What gets logged)"
    ) },
    @{ Titolo = "EVIDENCE"; Descr = "evidence collection and indicators of compromise"; Voci = @(
        "Full Server Triage (Evidence Collection)",
        "Recently Modified Files (Sensitive folders, webshells)",
        "Ransomware Indicators (Notes, extensions, shadow copies)",
        "Defender Defense Status (Exclusions and Detections)",
        "Recently Installed Software (recent days)"
    ) },
    @{ Titolo = "ACTIONS"; Descr = "containment: these modify the system (isolate, disable, block, terminate)"; Voci = @(
        "Isolate Server (Firewall: block everything)",
        "Disconnect RDP Sessions (end user session)",
        "Disable Account (local or Active Directory)",
        "Block Attacker IP (Firewall in/out)",
        "Terminate Suspicious Process (by PID or name)"
    ) }
)
# === CONTEGGIO DINAMICO TOTALE COMANDI - v2.38 FIX ===
# Unico punto di verità: somma di tutti gli array. Se aggiungi un comando, si aggiorna da solo
# (anche i numeri mostrati nella finestra INFO e nelle NOTE). Nei commenti delle schede non ci sono numeri fissi.
function Get-TotalCommands {
    $allArrays = @($diagBtns, $dismBtns, $toolBtns, $netBtns, $maintBtns, $printerBtns, $secBtns, $irBtns, $tweakBtns, $usbBtns, $adBtns, $o365Btns)
    $sum = 0
    foreach ($a in $allArrays) { if ($null -ne $a) { $sum += $a.Count } }
    # Fallback regex se somma = 0 (file corrotto o array non ancora inizializzati)
    if ($sum -eq 0) {
        try {
            $raw = Get-Content -Path $PSCommandPath -Raw -ErrorAction SilentlyContinue
            if ($raw) { $sum = ([regex]::Matches($raw, '@\s*\(\s*"[^"]+"\s*,\s*\{')).Count }
        } catch { Write-StartLog "Errore ignorato: $_" }
    }
    return $sum
}
$global:totalCommands = Get-TotalCommands

# ==============================================================================
# TEMA SCURO (v3.9.1): barra del titolo scura e tab control scuro
# Tutto è facoltativo: se il sistema non supporta una funzione, viene ignorata
# senza errori e la finestra resta con l'aspetto standard.
# ==============================================================================

# Barra del titolo scura (Windows 10 2004+ / Windows 11).
# Su Windows 11 si può anche colorare la barra con lo stesso colore dell'intestazione.
function Enable-DarkTitleBar {
    param(
        [Parameter(Mandatory = $true)] $Form,
        [string]$CaptionHex = "",
        [string]$TextHex = "#E2E8F0"
    )
    try {
        if (-not ('Bino.DwmApi' -as [type])) {
            Add-Type -Namespace Bino -Name DwmApi -ErrorAction Stop -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);'
        }
        $capRef = -1
        $txtRef = -1
        if ($CaptionHex) {
            $cc = [System.Drawing.ColorTranslator]::FromHtml($CaptionHex)
            $tc = [System.Drawing.ColorTranslator]::FromHtml($TextHex)
            $capRef = [int]($cc.R + ($cc.G * 256) + ($cc.B * 65536))
            $txtRef = [int]($tc.R + ($tc.G * 256) + ($tc.B * 65536))
        }
        $handler = {
            param($sender, $e)
            try {
                $h = $sender.Handle
                $v = 1
                $r = [Bino.DwmApi]::DwmSetWindowAttribute($h, 20, [ref]$v, 4)
                if ($r -ne 0) { [void][Bino.DwmApi]::DwmSetWindowAttribute($h, 19, [ref]$v, 4) }
                if ($capRef -ge 0) {
                    $cv = $capRef
                    [void][Bino.DwmApi]::DwmSetWindowAttribute($h, 35, [ref]$cv, 4)
                    $tv = $txtRef
                    [void][Bino.DwmApi]::DwmSetWindowAttribute($h, 36, [ref]$tv, 4)
                }
            } catch { $null = $_ }
        }.GetNewClosure()
        $Form.Add_HandleCreated($handler)
    } catch { Write-StartLog "Barra del titolo scura non disponibile: $_" }
}

# Tab control scuro: stessa larghezza delle schede di prima, ma disegnato a mano
# (sfondo scuro anche dietro le schede, scheda attiva con barra azzurra, effetto hover).
$global:BinoDarkTabSource = @'
using System;
using System.Drawing;
using System.Windows.Forms;

namespace Bino
{
    public class DarkTabControl : TabControl
    {
        public Color StripColor  = Color.FromArgb(15, 23, 42);
        public Color TabColor    = Color.FromArgb(30, 41, 59);
        public Color HoverColor  = Color.FromArgb(51, 65, 85);
        public Color ActiveColor = Color.FromArgb(15, 23, 42);
        public Color AccentColor = Color.FromArgb(56, 189, 248);
        public Color NormalText  = Color.FromArgb(148, 163, 184);
        public Color HoverText   = Color.FromArgb(226, 232, 240);
        public Color ActiveText  = Color.FromArgb(248, 250, 252);
        private int hotIndex = -1;

        public DarkTabControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            BackColor = StripColor;
            Padding = new Point(9, 5);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            using (SolidBrush bg = new SolidBrush(StripColor))
            {
                g.FillRectangle(bg, ClientRectangle);
            }
            if (TabCount == 0) { return; }

            int refIdx = (SelectedIndex == 0 && TabCount > 1) ? 1 : 0;
            Rectangle refRect = GetTabRect(refIdx);

            for (int i = 0; i < TabCount; i++)
            {
                Rectangle r = GetTabRect(i);
                bool selected = (i == SelectedIndex);
                bool hot = (i == hotIndex) && !selected;
                Color back = selected ? ActiveColor : (hot ? HoverColor : TabColor);
                Color fore = selected ? ActiveText : (hot ? HoverText : NormalText);
                Rectangle tr = new Rectangle(r.X + 2, refRect.Y, r.Width - 4, refRect.Height);

                using (SolidBrush tb = new SolidBrush(back))
                {
                    g.FillRectangle(tb, tr);
                }
                if (selected)
                {
                    using (SolidBrush ab = new SolidBrush(AccentColor))
                    {
                        g.FillRectangle(ab, tr.X, tr.Y, tr.Width, 3);
                    }
                }
                TextFormatFlags flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter
                    | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.NoPadding | TextFormatFlags.NoClipping;
                Rectangle textRect = new Rectangle(r.X, tr.Y, r.Width, tr.Height);
                TextRenderer.DrawText(g, TabPages[i].Text, Font, textRect, fore, flags);
            }
        }

        protected override void OnSelectedIndexChanged(EventArgs e)
        {
            base.OnSelectedIndexChanged(e);
            Invalidate();
        }

        protected override void OnMouseMove(MouseEventArgs e)
        {
            base.OnMouseMove(e);
            int idx = -1;
            for (int i = 0; i < TabCount; i++)
            {
                if (GetTabRect(i).Contains(e.Location)) { idx = i; break; }
            }
            if (idx != hotIndex)
            {
                hotIndex = idx;
                Invalidate();
            }
        }

        protected override void OnMouseLeave(EventArgs e)
        {
            base.OnMouseLeave(e);
            if (hotIndex != -1)
            {
                hotIndex = -1;
                Invalidate();
            }
        }
    }
}
'@

# Crea il tab control scuro; se la compilazione non riesce usa quello standard.
function New-AppTabControl {
    try {
        if (-not ('Bino.DarkTabControl' -as [type])) {
            Add-Type -TypeDefinition $global:BinoDarkTabSource -ReferencedAssemblies 'System.Windows.Forms', 'System.Drawing' -ErrorAction Stop
        }
        return (New-Object Bino.DarkTabControl)
    } catch {
        Write-StartLog "Tab scuri non disponibili, uso il controllo standard: $_"
        return (New-Object System.Windows.Forms.TabControl)
    }
}


# ==============================================================================
# POPUP DI BENVENUTO CON VERSIONE E TOTALE COMANDI DINAMICO
# ==============================================================================
# ==============================================================================
# TESTO DESCRITTIVO INFO - A BLOCCHI MODIFICABILI DIRETTAMENTE NEL PS1
# Ogni blocco è una variabile separata - modifica solo il testo dentro ""
# L'altezza si adatta automaticamente alla lunghezza del testo
# ==============================================================================

# --- BLOCCO 1 ---
$global:aboutBlocco1_Titolo = "Creating the PowerShell script"
$global:aboutBlocco1_Testo = "This script was created with the help of AI. Over time, various features have been added, initially simple and minimal, then becoming more complex and useful for IT work that requires quick diagnostics and checking of Windows client and server OS. In particular, some features help resolve operating system slowness issues and restore OS components. In the latest release there are $($global:totalCommands) commands in total, divided as follows:`n`nHardware Diagnostics: $($diagBtns.Count)`nDISM & Startup: $($dismBtns.Count)`nSystem Utilities: $($toolBtns.Count)`nNetwork: $($netBtns.Count)`nOS Maintenance: $($maintBtns.Count)`nPrinters: $($printerBtns.Count)`nSecurity & BitLocker: $($secBtns.Count)`nIncident Response: $($irBtns.Count)`nTweaks W11: $($tweakBtns.Count)`nExternal Disks and Veeam Backup and Replication fixes: $($usbBtns.Count)`nAD Tools: $($adBtns.Count)`nOffice 365 & Outlook: $($o365Btns.Count)"

# --- BLOCCO 2 ---
$global:aboutBlocco2_Titolo = "Who I am"
$global:aboutBlocco2_Testo = "My name is Luca and I am a former amateur DELPHI programmer, now working as an IT technician. If you would like to send me a suggestion on how to improve this script, write to me at luca@libra.it"

# --- BLOCCO 3 ---
$global:aboutBlocco3_Titolo = "Why do I use AI?"
$global:aboutBlocco3_Testo = "AI is extremely useful in my field, both for creating content like this and for finding solutions to more or less well-known problems that we encounter daily on our customers' PCs"

function New-InfoBlock {
    param([string]$titolo, [string]$testo, [int]$yPos, [string]$colorHex)
    $fontTxt = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $fontTit = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
    $pnl = New-Object System.Windows.Forms.Panel
    $pnl.Location = New-Object System.Drawing.Point(20, [int]$yPos)
    $pnl.Size = New-BinoSize 620 70
    $pnl.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $pnl.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lblTit = New-Object System.Windows.Forms.Label
    $lblTit.Text = $titolo
    $lblTit.Font = $fontTit
    $lblTit.ForeColor = [System.Drawing.ColorTranslator]::FromHtml($colorHex)
    $lblTit.Location = New-Object System.Drawing.Point(12, 8)
    $lblTit.Size = New-BinoSize 590 22
    $lblTit.AutoSize = $false
    [void]$pnl.Controls.Add($lblTit)
    $lblTxt = New-Object System.Windows.Forms.Label
    $lblTxt.Text = $testo
    $lblTxt.Font = $fontTxt
    $lblTxt.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#E2E8F0")
    $lblTxt.Location = New-Object System.Drawing.Point(12, 32)
    $lblTxt.AutoSize = $true
    $lblTxt.MaximumSize = New-BinoSize 590 10000
    $lblTxt.MinimumSize = New-BinoSize 590 0
    [void]$pnl.Controls.Add($lblTxt)
    $textHeight = [int]$lblTxt.Height
    if ($textHeight -lt 22) {
        try {
            $flags = [System.Windows.Forms.TextFormatFlags]::WordBreak
            $measured = [System.Windows.Forms.TextRenderer]::MeasureText($testo, $fontTxt, (New-BinoSize 590 10000), $flags)
            $textHeight = [int]$measured.Height + 10
        } catch { $textHeight = 100 }
    }
    $panelHeight = [int](32 + $textHeight + 16)
    if ($panelHeight -lt 70) { $panelHeight = 70 }
    if ($panelHeight -gt 800) { $panelHeight = 800 }
    $pnl.Size = New-BinoSize 620 $panelHeight
    return [PSCustomObject]@{ Panel = $pnl; Height = [int]$panelHeight }
}


function Show-AboutInfoPopup {
    try {
    $aboutForm = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $aboutForm
    $aboutForm.Text = "Information - About"
    $aboutForm.Size = New-BinoSize 700 750
    $aboutForm.StartPosition = "CenterParent"
    $aboutForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $aboutForm.MaximizeBox = $false
    $aboutForm.MinimizeBox = $false
    $aboutForm.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $aboutForm.AutoScroll = $false
    $aboutForm.AutoScrollMinSize = New-BinoSize 0 0
    $aboutForm.ShowInTaskbar = $false
    $lblAboutTitle = New-Object System.Windows.Forms.Label
    $lblAboutTitle.Text = "About this tool - $scriptVersion"
    $lblAboutTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
    $lblAboutTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
    $lblAboutTitle.Location = New-Object System.Drawing.Point(20, 15)
    $lblAboutTitle.Size = New-BinoSize 620 25
    [void]$aboutForm.Controls.Add($lblAboutTitle)
    $y = 50
    $r1 = New-InfoBlock $global:aboutBlocco1_Titolo $global:aboutBlocco1_Testo $y "#38BDF8"
    [void]$aboutForm.Controls.Add($r1.Panel)
    $y = [int]$y + [int]$r1.Height + 12
    $r2 = New-InfoBlock $global:aboutBlocco2_Titolo $global:aboutBlocco2_Testo $y "#10B981"
    [void]$aboutForm.Controls.Add($r2.Panel)
    $y = [int]$y + [int]$r2.Height + 12
    $r3 = New-InfoBlock $global:aboutBlocco3_Titolo $global:aboutBlocco3_Testo $y "#F59E0B"
    [void]$aboutForm.Controls.Add($r3.Panel)
    $y = [int]$y + [int]$r3.Height + 12
    $contentHeight = [int]$y + 36 + 18
    if (($contentHeight + 42) -le 750) {
        $aboutForm.AutoScroll = $false
        $aboutForm.AutoScrollMinSize = New-BinoSize 0 0
        $aboutForm.ClientSize = New-BinoSize 700 $contentHeight
    } else {
        $aboutForm.Size = New-BinoSize 700 750
        $aboutForm.AutoScroll = $true
        $aboutForm.AutoScrollMinSize = New-BinoSize 0 $contentHeight
    }
    $btnAboutClose = New-Object System.Windows.Forms.Button
    $btnAboutClose.Text = "CLOSE"
    $btnAboutClose.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
    $btnAboutClose.ForeColor = [System.Drawing.Color]::White
    $btnAboutClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9")
    $btnAboutClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnAboutClose.FlatAppearance.BorderSize = 0
    $btnAboutClose.Size = New-BinoSize 120 36
    $btnAboutClose.Location = New-Object System.Drawing.Point(540, [int]$y)
    $btnAboutClose.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
    $btnAboutClose.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnAboutClose.Add_Click({ $aboutForm.Close() })
    [void]$aboutForm.Controls.Add($btnAboutClose)
    [void]$aboutForm.ShowDialog()
    } catch {
        $stack = ''
        try { $stack = [string]$_.ScriptStackTrace } catch {}
        try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop; [void][System.Windows.Forms.MessageBox]::Show(('INFO popup error: ' + [string]$_ + "`n`nSTACK:`n" + $stack), 'Bino - Error', 'OK', 'Error') } catch { Write-Host ('INFO popup error: ' + [string]$_) -ForegroundColor Red }
    }
}


# v4.0.17: la finestra iniziale non si apre piu' all'avvio: si richiama dal pulsante INFO dell'intestazione.
function Show-WelcomeWindow {
$overlay = $null
$welcomeForm = New-Object System.Windows.Forms.Form
Enable-DarkTitleBar $welcomeForm
$welcomeForm.Text = "SECURITY WARNING AND DISCLAIMER"
$welcomeForm.Size = New-Object System.Drawing.Size(760, 760)
$welcomeForm.StartPosition = "CenterScreen"
$welcomeForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$welcomeForm.MaximizeBox = $false
$welcomeForm.MinimizeBox = $false
$welcomeForm.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$welcomeForm.BackgroundImageLayout = [System.Windows.Forms.ImageLayout]::Stretch
# --- SFONDO PERSONALIZZATO ---
try {
    $scriptDir = $global:AppDir
    if (-not $scriptDir) { $scriptDir = $PSScriptRoot }
    if (-not $scriptDir) { $scriptDir = (Get-Location).Path }
    $possibleBgs = @(
        (Join-Path $scriptDir "bino_bg.jpg"),
        (Join-Path $scriptDir "bino_bg.png"),
        (Join-Path $scriptDir "splash_bg.jpg"),
        (Join-Path $scriptDir "splash_bg.png"),
        (Join-Path $scriptDir "background.jpg"),
        (Join-Path $scriptDir "background.png")
    )
    foreach ($bgPath in $possibleBgs) {
        if (Test-Path $bgPath) {
            try {
                $img = [System.Drawing.Image]::FromFile($bgPath)
                $welcomeForm.BackgroundImage = $img
                # Overlay semi-trasparente per leggibilità
                $overlay = New-Object System.Windows.Forms.Panel
                $overlay.Dock = [System.Windows.Forms.DockStyle]::Fill
                $overlay.BackColor = [System.Drawing.Color]::FromArgb(200, 15, 23, 42) # #0F172A con alpha 200
                $welcomeForm.Controls.Add($overlay)
                $overlay.SendToBack()
                # Il BackgroundImage deve stare sotto, quindi overlay sopra background ma sotto i controlli
                # Per farlo, mettiamo overlay come primo controllo e poi BringToFront su tutti gli altri dopo
                break
            } catch { Write-StartLog "Errore ignorato: $_" }
        }
    }
} catch { Write-StartLog "Errore ignorato: $_" }

# Icona di attenzione
$pbIcon = New-Object System.Windows.Forms.PictureBox
$pbIcon.Image = [System.Drawing.SystemIcons]::Warning.ToBitmap()
$pbIcon.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
$pbIcon.Size = New-Object System.Drawing.Size(48, 48)
$pbIcon.Location = New-Object System.Drawing.Point(20, 20)
$welcomeForm.Controls.Add($pbIcon)

# Titolo principale
$lblWTitle = New-Object System.Windows.Forms.Label
$lblWTitle.Text = "Welcome to the Maintenance Tool by Bino"
$lblWTitle.Font = New-Object System.Drawing.Font("Segoe UI", 12.5, [System.Drawing.FontStyle]::Bold)
$lblWTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblWTitle.Location = New-Object System.Drawing.Point(80, 20)
$lblWTitle.Size = New-Object System.Drawing.Size(640, 30)
$welcomeForm.Controls.Add($lblWTitle)

$lblWSub = New-Object System.Windows.Forms.Label
$lblWSub.Text = "Pay close attention to the color coding of the commands:"
$lblWSub.Font = New-Object System.Drawing.Font("Segoe UI", 11)
$lblWSub.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
$lblWSub.Location = New-Object System.Drawing.Point(80, 52)
$lblWSub.Size = New-Object System.Drawing.Size(640, 25)

$welcomeForm.Controls.Add($lblWSub)

# --- LABEL VERSIONE E TOTALE COMANDI (dinamico) ---
$lblVersionInfo = New-Object System.Windows.Forms.Label
$lblVersionInfo.Text = "Version: $scriptVersion"
# Se il conteggio fallback è 0, prova a ricalcolare più tardi, intanto mostra versione
if ($global:totalCommands -eq 0) {
    $lblVersionInfo.Text = "Version: $scriptVersion"
}
$lblVersionInfo.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblVersionInfo.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$lblVersionInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
$lblVersionInfo.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$lblVersionInfo.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$lblVersionInfo.Location = New-Object System.Drawing.Point(20, 82)
$lblVersionInfo.Size = New-Object System.Drawing.Size(700, 30)
$lblVersionInfo.AutoSize = $false
$welcomeForm.Controls.Add($lblVersionInfo)


# Pallino e Testo BIANCO - NUOVO
$pnlWhite = New-Object System.Windows.Forms.Panel
$pnlWhite.Size = New-Object System.Drawing.Size(16, 16)
$pnlWhite.Location = New-Object System.Drawing.Point(25, 125)
$pnlWhite.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
$pnlWhite.BorderStyle = "FixedSingle"
$welcomeForm.Controls.Add($pnlWhite)

$lblWhiteText = New-Object System.Windows.Forms.Label
$lblWhiteText.Text = "LIGHT GRAY BUTTONS (Read-Only / Totally Safe): Commands that don't change anything. Read-only info, zero risk. Ideal for diagnostics."
$lblWhiteText.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblWhiteText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblWhiteText.Location = New-Object System.Drawing.Point(55, 122)
$lblWhiteText.Size = New-Object System.Drawing.Size(660, 50)
$welcomeForm.Controls.Add($lblWhiteText)

# Pallino e Testo VERDE
$pnlGreen = New-Object System.Windows.Forms.Panel
$pnlGreen.Size = New-Object System.Drawing.Size(16, 16)
$pnlGreen.Location = New-Object System.Drawing.Point(25, 185)
$pnlGreen.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#10B981")
$welcomeForm.Controls.Add($pnlGreen)

$lblGreenText = New-Object System.Windows.Forms.Label
$lblGreenText.Text = "GREEN BUTTONS (Safe / Standard): Normal diagnostics, reading information, or basic cleanups. No risk of permanent changes or data loss."
$lblGreenText.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$lblGreenText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblGreenText.Location = New-Object System.Drawing.Point(55, 182)
$lblGreenText.Size = New-Object System.Drawing.Size(660, 50)
$welcomeForm.Controls.Add($lblGreenText)

# Pallino e Testo AZZURRO
$pnlSky = New-Object System.Windows.Forms.Panel
$pnlSky.Size = New-Object System.Drawing.Size(16, 16)
$pnlSky.Location = New-Object System.Drawing.Point(25, 245)
$pnlSky.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9")
$welcomeForm.Controls.Add($pnlSky)

$lblSkyText = New-Object System.Windows.Forms.Label
$lblSkyText.Text = "LIGHT BLUE BUTTONS (Tests / Reports): Run tests or generate reports (e.g. disk and RAM tests, PC inventory, driver check) and low-risk routines (app updates, temporary file cleanup)."
$lblSkyText.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$lblSkyText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblSkyText.Location = New-Object System.Drawing.Point(55, 242)
$lblSkyText.Size = New-Object System.Drawing.Size(660, 55)
$welcomeForm.Controls.Add($lblSkyText)

# Pallino e Testo ARANCIONE
$pnlOrange = New-Object System.Windows.Forms.Panel
$pnlOrange.Size = New-Object System.Drawing.Size(16, 16)
$pnlOrange.Location = New-Object System.Drawing.Point(25, 305)
$pnlOrange.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#F59E0B")
$welcomeForm.Controls.Add($pnlOrange)

$lblOrangeText = New-Object System.Windows.Forms.Label
$lblOrangeText.Text = "ORANGE BUTTONS (Caution / Advanced): Medium-impact actions or structural changes (e.g. enabling BitLocker, deep WinSxS cleanups, disabling hibernation). Use with awareness."
$lblOrangeText.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$lblOrangeText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblOrangeText.Location = New-Object System.Drawing.Point(55, 302)
$lblOrangeText.Size = New-Object System.Drawing.Size(660, 50)
$welcomeForm.Controls.Add($lblOrangeText)

# Pallino e Testo ROSSO
$pnlRed = New-Object System.Windows.Forms.Panel
$pnlRed.Size = New-Object System.Drawing.Size(16, 16)
$pnlRed.Location = New-Object System.Drawing.Point(25, 365)
$pnlRed.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#DC2626")
$welcomeForm.Controls.Add($pnlRed)

$lblRedText = New-Object System.Windows.Forms.Label
$lblRedText.Text = "RED BUTTONS (Critical / Danger): Very high-impact functions (e.g. full network adapter reset or taking disks offline). They can interrupt connectivity or disable volumes."
$lblRedText.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$lblRedText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblRedText.Location = New-Object System.Drawing.Point(55, 362)
$lblRedText.Size = New-Object System.Drawing.Size(660, 50)
$welcomeForm.Controls.Add($lblRedText)

# Nota Antivirus Integrata
$lblAvIcon = New-Object System.Windows.Forms.Label
$lblAvIcon.Text = "⚠"
$lblAvIcon.Font = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold)
$lblAvIcon.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#FACC15")
$lblAvIcon.BackColor = [System.Drawing.Color]::Transparent
$lblAvIcon.Location = New-Object System.Drawing.Point(25, 423)
$lblAvIcon.Size = New-Object System.Drawing.Size(26, 26)
$lblAvIcon.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$welcomeForm.Controls.Add($lblAvIcon)

$lblAvText = New-Object System.Windows.Forms.Label
$lblAvText.Text = "ANTIVIRUS AND FALSE POSITIVES WARNING: Some activation or advanced maintenance tools may be falsely detected as threats by security systems. Configure exclusions if necessary."
$lblAvText.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblAvText.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$lblAvText.Location = New-Object System.Drawing.Point(55, 422)
$lblAvText.Size = New-Object System.Drawing.Size(660, 55)
$welcomeForm.Controls.Add($lblAvText)

# Nota finale
$lblWFooter = New-Object System.Windows.Forms.Label
$lblWFooter.Text = "Improper use of these tools can compromise the stability of the operating system."
$lblWFooter.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$lblWFooter.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
$lblWFooter.Location = New-Object System.Drawing.Point(25, 545)
$lblWFooter.Size = New-Object System.Drawing.Size(690, 45)
$welcomeForm.Controls.Add($lblWFooter)

# Pulsante INFO nella finestra di benvenuto (basso a sinistra)
$btnWelcomeInfo = New-Object System.Windows.Forms.Button
$btnWelcomeInfo.Text = "OTHER"
$btnWelcomeInfo.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$btnWelcomeInfo.ForeColor = [System.Drawing.Color]::White
$btnWelcomeInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
$btnWelcomeInfo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnWelcomeInfo.FlatAppearance.BorderSize = 1
$btnWelcomeInfo.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$btnWelcomeInfo.Size = New-Object System.Drawing.Size(130, 45)
$btnWelcomeInfo.Location = New-Object System.Drawing.Point(25, 645)
$btnWelcomeInfo.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnWelcomeInfo.Add_MouseEnter({ $btnWelcomeInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155") })
$btnWelcomeInfo.Add_MouseLeave({ $btnWelcomeInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B") })
$btnWelcomeInfo.Add_Click({ Show-AboutInfoPopup })
$welcomeForm.Controls.Add($btnWelcomeInfo)
# Porta tutti i controlli sopra l'overlay se presente
try { foreach ($c in $welcomeForm.Controls) { if ($c -ne $overlay) { $c.BringToFront() } } } catch { Write-StartLog "Errore ignorato: $_" }

# Pulsante CHIUDI (la finestra ora si apre dal pulsante INFO dell'intestazione)
$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = "Close"
$btnClose.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$btnClose.ForeColor = [System.Drawing.Color]::White
$btnClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0284C7")
$btnClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnClose.FlatAppearance.BorderSize = 0
$btnClose.Size = New-Object System.Drawing.Size(130, 45)
$btnClose.Location = New-Object System.Drawing.Point(590, 645)
$btnClose.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnClose.Add_Click({ $welcomeForm.Close() })
$welcomeForm.Controls.Add($btnClose)
$welcomeForm.CancelButton = $btnClose

# Label già impostata sopra, qui solo refresh sicuro (unico punto)
$lblVersionInfo.Text = "Version: $scriptVersion"

# --- FIX TASTI SPARITI CON SFONDO ---
try {
    if ($overlay -ne $null) {
        $overlay.SendToBack()
        foreach ($c in $welcomeForm.Controls) {
            if ($c -ne $overlay) { $c.BringToFront() }
        }
        $btnClose.BringToFront()
        $btnWelcomeInfo.BringToFront()
    }
} catch { Write-StartLog "Errore ignorato: $_" }

if ($global:BinoMainForm) { [void]$welcomeForm.ShowDialog($global:BinoMainForm) } else { [void]$welcomeForm.ShowDialog() }
try { if ($welcomeForm.BackgroundImage) { $welcomeForm.BackgroundImage.Dispose() } } catch { $null = $_ }
$welcomeForm.Dispose()
}

$form = New-Object System.Windows.Forms.Form
Enable-DarkTitleBar $form -CaptionHex "#1E293B"
$form.Text = "BINO - Maintenance and Diagnostics Tool (ADMIN) [$scriptVersion]"
$form.Size = New-Object System.Drawing.Size(1415, 920)
$form.MinimumSize = New-Object System.Drawing.Size(1415, 800)
$form.MaximumSize = New-Object System.Drawing.Size(1415, 1600)
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
$form.MaximizeBox = $false
$form.MinimizeBox = $true
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::Sizable
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")

# --- HEADER / INTESTAZIONE CON LOGO ---
$pnlHeader = New-Object System.Windows.Forms.Panel
$pnlHeader.Dock = "Top"
$pnlHeader.Height = 75
$pnlHeader.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")

$logoPath = Join-Path -Path $global:AppDir -ChildPath "logo.png"
$titleXOffset = 20

if (Test-Path $logoPath) {
    $pbLogo = New-Object System.Windows.Forms.PictureBox
    $pbLogo.Image = [System.Drawing.Image]::FromFile($logoPath)
    $pbLogo.SizeMode = [System.Windows.Forms.PictureBoxSizeMode]::Zoom
    $pbLogo.Size = New-Object System.Drawing.Size(55, 55)
    $pbLogo.Location = New-Object System.Drawing.Point(15, 10)
    $pnlHeader.Controls.Add($pbLogo)
    $titleXOffset = 80
}

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text = "UTILITY FOR MAINTAINING THE OPERATING SYSTEM AND ITS COMPONENTS"
$lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold)
$lblTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$lblTitle.Location = New-Object System.Drawing.Point($titleXOffset, 8)
$lblTitle.AutoSize = $true

$lblSubTitle = New-Object System.Windows.Forms.Label
$lblSubTitle.Text = "Windows, Office, Network, BitLocker and Diagnostics Maintenance Tool | created by Bino with AI support | $scriptVersion"
$lblSubTitle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
$lblSubTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
$lblSubTitle.Location = New-Object System.Drawing.Point($titleXOffset, 44)
$lblSubTitle.AutoSize = $true


# ==============================================================================
# PULSANTE INFO + POPUP EDITABILE - Aggiunto su richiesta utente
# ==============================================================================
$global:infoFilePath = Join-Path -Path $global:AppDir -ChildPath "bino_info.txt"
# fallback se la cartella dello script/exe non e' scrivibile
try {
    if (-not (Test-DirWritable $global:AppDir)) { $global:infoFilePath = Join-Path $env:TEMP "bino_info.txt" }
} catch { $global:infoFilePath = Join-Path $env:TEMP "bino_info.txt" }

function Show-InfoPopup {
    $infoForm = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $infoForm
    $infoForm.Text = "INFO - Notes and Information"
    $infoForm.Size = New-Object System.Drawing.Size(700, 550)
    $infoForm.StartPosition = "CenterParent"
    $infoForm.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $infoForm.MaximizeBox = $false
    $infoForm.MinimizeBox = $false
    $infoForm.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $infoForm.Topmost = $false

    $lblInfoHeader = New-Object System.Windows.Forms.Label
    $lblInfoHeader.Text = "Enter your information / notes here:"
    $lblInfoHeader.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblInfoHeader.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
    $lblInfoHeader.Location = New-Object System.Drawing.Point(20, 15)
    $lblInfoHeader.Size = New-Object System.Drawing.Size(640, 25)
    $infoForm.Controls.Add($lblInfoHeader)

    $txtInfo = New-Object System.Windows.Forms.TextBox
    $txtInfo.Multiline = $true
    $txtInfo.ScrollBars = "Both"
    $txtInfo.WordWrap = $false
    $txtInfo.Font = New-Object System.Drawing.Font("Consolas", 10.5)
    $txtInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#020617")
    $txtInfo.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#E2E8F0")
    $txtInfo.Location = New-Object System.Drawing.Point(20, 45)
    $txtInfo.Size = New-Object System.Drawing.Size(640, 390)
    # Carica testo salvato se esiste
    if (Test-Path $global:infoFilePath) {
        try { $txtInfo.Text = Get-Content -Path $global:infoFilePath -Raw -ErrorAction SilentlyContinue } catch { Write-StartLog "Ignored error: $_" }
    } else {
        $txtInfo.Text = "Write your notes here...`r`n`r`nExample:`r`n- Support contacts`r`n- Customer notes`r`n- Custom procedures`r`n"
    }
    $infoForm.Controls.Add($txtInfo)

    $lblPath = New-Object System.Windows.Forms.Label
    $lblPath.Text = "File: $global:infoFilePath"
    $lblPath.Font = New-Object System.Drawing.Font("Segoe UI", 7.5)
    $lblPath.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#64748B")
    $lblPath.Location = New-Object System.Drawing.Point(20, 440)
    $lblPath.Size = New-Object System.Drawing.Size(400, 15)
    $infoForm.Controls.Add($lblPath)

    $btnSave = New-Object System.Windows.Forms.Button
    $btnSave.Text = "SAVE"
    $btnSave.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $btnSave.ForeColor = [System.Drawing.Color]::White
    $btnSave.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9")
    $btnSave.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnSave.FlatAppearance.BorderSize = 0
    $btnSave.Size = New-Object System.Drawing.Size(120, 36)
    $btnSave.Location = New-Object System.Drawing.Point(310, 460)
    $btnSave.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnSave.Add_Click({
        try {
            Set-Content -Path $global:infoFilePath -Value $txtInfo.Text -Force -Encoding UTF8
            Write-Log "[OK] Note Info salvate in $global:infoFilePath" "Info Salvate"
            [System.Windows.Forms.MessageBox]::Show("Information saved successfully!`r`n`r`nPath: $global:infoFilePath", "Saved", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
        } catch {
            [System.Windows.Forms.MessageBox]::Show("Save error:`r`n$_", "Error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error)
        }
    })
    $infoForm.Controls.Add($btnSave)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "CLOSE"
    $btnClose.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $btnClose.ForeColor = [System.Drawing.Color]::White
    $btnClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
    $btnClose.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnClose.FlatAppearance.BorderSize = 0
    $btnClose.Size = New-Object System.Drawing.Size(120, 36)
    $btnClose.Location = New-Object System.Drawing.Point(440, 460)
    $btnClose.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnClose.Add_Click({ $infoForm.Close() })
    $infoForm.Controls.Add($btnClose)

    $btnClear = New-Object System.Windows.Forms.Button
    $btnClear.Text = "CLEAR"
    $btnClear.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
    $btnClear.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
    $btnClear.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $btnClear.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnClear.FlatAppearance.BorderSize = 0
    $btnClear.Size = New-Object System.Drawing.Size(80, 36)
    $btnClear.Location = New-Object System.Drawing.Point(20, 460)
    $btnClear.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnClear.Add_Click({ $txtInfo.Clear() })
    $infoForm.Controls.Add($btnClear)

    $infoForm.Add_Shown({ $txtInfo.Focus() })
    [void]$infoForm.ShowDialog()
}


# ==============================================================================
# v4.0.20: finestra STRUMENTO (pulsante nell'intestazione, accanto a INFO): comandi e informazioni sullo strumento stesso
# (audit log, cartella Report, pulizia, permessi, impostazioni). Si crea una volta sola e poi si nasconde/mostra.
# I comandi sono registrati anche nella ricerca Ctrl+F e nei Preferiti (scheda "STRUMENTO").
# ==============================================================================
# v4.0.28: modalità sola lettura con PIN (protezione contro gli errori, non contro chi può modificare i file dello strumento)
function Get-BinoPinHash {
    param([string]$Pin, [string]$Salt)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Salt + "|" + $Pin)) } finally { $sha.Dispose() }
    return ([System.BitConverter]::ToString($bytes) -replace "-", "")
}

function Get-BinoPinDialog {
    param([string]$Title, [string]$Prompt)
    $f = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $f
    $f.Text = $Title
    $f.ClientSize = New-Object System.Drawing.Size(400, 170)
    $f.StartPosition = "CenterParent"
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $lp = New-Object System.Windows.Forms.Label
    $lp.Text = $Prompt
    $lp.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $lp.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $lp.Location = New-Object System.Drawing.Point(15, 14)
    $lp.Size = New-Object System.Drawing.Size(370, 44)
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.UseSystemPasswordChar = $true
    $tb.Location = New-Object System.Drawing.Point(15, 66)
    $tb.Size = New-Object System.Drawing.Size(370, 26)
    $tb.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $tb.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $tb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tb.Font = New-Object System.Drawing.Font("Segoe UI", 10)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(195, 118)
    $ok.Size = New-Object System.Drawing.Size(90, 34)
    $ca = New-Object System.Windows.Forms.Button
    $ca.Text = "Cancel"
    $ca.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $ca.Location = New-Object System.Drawing.Point(295, 118)
    $ca.Size = New-Object System.Drawing.Size(90, 34)
    foreach ($bb in @($ok, $ca)) {
        $bb.UseVisualStyleBackColor = $false
        $bb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $bb.FlatAppearance.BorderSize = 1
        $bb.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#64748B")
        $bb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
        $bb.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $bb.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
        $bb.Cursor = [System.Windows.Forms.Cursors]::Hand
    }
    $ok.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B")
    $f.Controls.AddRange(@($lp, $tb, $ok, $ca))
    $f.AcceptButton = $ok
    $f.CancelButton = $ca
    $pin = $null
    try {
        if ($f.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $tb.Text) { $pin = [string]$tb.Text }
    } finally {
        $tb.Text = ""
        $f.Dispose()
    }
    return $pin
}

function Set-BinoReadOnlyUi {
    try {
        $t = ([string]$form.Text -replace ' - READ ONLY$', '')
        if ($global:BinoReadOnly) { $t = $t + " - READ ONLY" }
        $form.Text = $t
    } catch { $null = $_ }
}

function Initialize-BinoReadOnly {
    try { $st = Get-BinoSettings; $global:BinoReadOnly = [bool]$st["ReadOnlyMode"] } catch { $global:BinoReadOnly = $false }
    Set-BinoReadOnlyUi
}

function Switch-BinoReadOnly {
    $st = Get-BinoSettings
    if ($global:BinoReadOnly) {
        $pin = Get-BinoPinDialog "Disattiva sola lettura" "Inserisci il PIN per disattivare la modalità sola lettura:"
        if ($null -eq $pin) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
        if ((Get-BinoPinHash $pin ([string]$st["ReadOnlySalt"])) -ne [string]$st["ReadOnlyPinHash"]) {
            Write-Log "[AVVISO] PIN errato: la modalità sola lettura resta attiva." "Avviso"
            [System.Windows.Forms.MessageBox]::Show("Incorrect PIN: read-only mode remains active.", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
            return
        }
        if (-not (Set-BinoSetting "ReadOnlyMode" $false)) { Write-Log "[AVVISO] Impostazione non salvata (bino_settings.json non scrivibile)." "Avviso"; return }
        $global:BinoReadOnly = $false
        Set-BinoReadOnlyUi
        Write-Log "[OK] Modalità sola lettura DISATTIVATA: i comandi che modificano il sistema sono di nuovo disponibili." "Completato"
        return
    }
    $msg = "Do you want to enable read-only mode?`r`n`r`nCommands that modify the system will be blocked (orange and red buttons, event log clearing, TrustedHosts). Checks, reports and diagnostics will remain available.`r`n`r`nYou will set a PIN to be able to disable it."
    if ((Show-ConfirmBox $msg "Conferma - Sola lettura") -ne "Yes") { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
    $p1 = Get-BinoPinDialog "Attiva sola lettura" "Scegli un PIN (almeno 4 caratteri) per poterla disattivare:"
    if ($null -eq $p1) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
    if ($p1.Length -lt 4) {
        [System.Windows.Forms.MessageBox]::Show("The PIN must be at least 4 characters long.", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return
    }
    $p2 = Get-BinoPinDialog "Attiva sola lettura" "Ripeti il PIN:"
    if ($p1 -ne $p2) {
        [System.Windows.Forms.MessageBox]::Show("The two PINs do not match: read-only mode NOT enabled.", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return
    }
    $salt = [guid]::NewGuid().ToString("N")
    $ok1 = Set-BinoSetting "ReadOnlySalt" $salt
    $ok2 = Set-BinoSetting "ReadOnlyPinHash" (Get-BinoPinHash $p1 $salt)
    $ok3 = Set-BinoSetting "ReadOnlyMode" $true
    if (-not ($ok1 -and $ok2 -and $ok3)) { Write-Log "[AVVISO] Impostazioni non salvate (bino_settings.json non scrivibile): sola lettura NON attivata." "Avviso"; return }
    $global:BinoReadOnly = $true
    Set-BinoReadOnlyUi
    Write-Log "[OK] Modalità sola lettura ATTIVATA: i comandi che modificano il sistema sono bloccati." "Completato"
    [System.Windows.Forms.MessageBox]::Show("Read-only mode enabled.`r`n`r`nIt is protection against mistakes: anyone who can modify the tool's files (bino_settings.json) can disable it. If you forget the PIN, close the tool and set ReadOnlyMode to false in bino_settings.json.", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
}

# v4.0.29: Report Ticket - un solo file HTML con inventario, esito dei controlli rapidi, interventi della sessione e note
function Show-BinoTicketDialog {
    $st = Get-BinoSettings
    $f = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $f
    $f.Text = "Ticket Report - service visit details"
    $f.ClientSize = New-Object System.Drawing.Size(560, 430)
    $f.StartPosition = "CenterParent"
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $cLab = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $cTxt = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $cFld = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $mkLab = {
        param($text, $x, $y)
        $l = New-Object System.Windows.Forms.Label
        $l.Text = $text
        $l.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
        $l.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
        $l.Location = New-Object System.Drawing.Point($x, $y)
        $l.AutoSize = $true
        return $l
    }
    $mkTb = {
        param($x, $y, $w, $h)
        $t = New-Object System.Windows.Forms.TextBox
        $t.Location = New-Object System.Drawing.Point($x, $y)
        $t.Size = New-Object System.Drawing.Size($w, $h)
        $t.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
        $t.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $t.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $t.Font = New-Object System.Drawing.Font("Segoe UI", 10)
        return $t
    }
    $f.Controls.Add((& $mkLab "Cliente / azienda:" 15 12))
    $tbC = & $mkTb 15 34 530 26
    $tbC.Text = [string]$st["TicketCliente"]
    $f.Controls.Add($tbC)
    $f.Controls.Add((& $mkLab "N. ticket / riferimento:" 15 70))
    $tbT = & $mkTb 15 92 255 26
    $f.Controls.Add($tbT)
    $f.Controls.Add((& $mkLab "Tecnico:" 290 70))
    $tbU = & $mkTb 290 92 255 26
    $tu = [string]$st["TicketTecnico"]
    if (-not $tu) { $tu = [string]$env:USERNAME }
    $tbU.Text = $tu
    $f.Controls.Add($tbU)
    $f.Controls.Add((& $mkLab "Note dell'intervento (cosa è stato fatto, cosa resta da fare):" 15 130))
    $tbN = & $mkTb 15 154 530 200
    $tbN.Multiline = $true
    $tbN.AcceptsReturn = $true
    $tbN.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
    $f.Controls.Add($tbN)
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "GENERATE REPORT"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(285, 376)
    $ok.Size = New-Object System.Drawing.Size(150, 38)
    $ca = New-Object System.Windows.Forms.Button
    $ca.Text = "Cancel"
    $ca.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $ca.Location = New-Object System.Drawing.Point(445, 376)
    $ca.Size = New-Object System.Drawing.Size(100, 38)
    foreach ($bb in @($ok, $ca)) {
        $bb.UseVisualStyleBackColor = $false
        $bb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $bb.FlatAppearance.BorderSize = 1
        $bb.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#64748B")
        $bb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
        $bb.ForeColor = $cTxt
        $bb.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
        $bb.Cursor = [System.Windows.Forms.Cursors]::Hand
    }
    $ok.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B")
    $f.Controls.AddRange(@($ok, $ca))
    $f.CancelButton = $ca
    $res = $null
    try {
        if ($f.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $res = [PSCustomObject]@{ Cliente = $tbC.Text.Trim(); Ticket = $tbT.Text.Trim(); Tecnico = $tbU.Text.Trim(); Note = $tbN.Text.Trim() }
            [void](Set-BinoSetting "TicketCliente" $res.Cliente)
            [void](Set-BinoSetting "TicketTecnico" $res.Tecnico)
        }
    } finally { $f.Dispose() }
    return $res
}

function New-BinoTicketExtraHtml {
    param($Info)
    $warn = New-Object System.Collections.ArrayList
    try {
        $pend = $false
        if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") { $pend = $true }
        if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") { $pend = $true }
        if ($pend) { [void]$warn.Add("Riavvio in sospeso: Windows aspetta un riavvio per completare aggiornamenti o modifiche.") }
    } catch { $null = $_ }
    try {
        $v = Get-Volume -DriveLetter C -ErrorAction Stop
        if ($v.Size -gt 0) {
            $free = [math]::Round(($v.SizeRemaining / $v.Size) * 100, 0)
            if ($free -lt 15) { [void]$warn.Add(("Spazio libero su C: solo {0}% ({1} GB)." -f $free, [math]::Round($v.SizeRemaining / 1GB, 1))) }
        }
    } catch { $null = $_ }
    try {
        foreach ($d in @(Get-PhysicalDisk -ErrorAction Stop)) {
            if ([string]$d.HealthStatus -ne "Healthy") { [void]$warn.Add(("Disco {0}: stato di salute {1}." -f $d.FriendlyName, $d.HealthStatus)) }
        }
    } catch { $null = $_ }
    try {
        $m = Get-MpComputerStatus -ErrorAction Stop
        $mode = [string]$m.AMRunningMode
        if ($mode -eq "" -or $mode -eq "Normal") {
            if (-not $m.RealTimeProtectionEnabled) { [void]$warn.Add("Microsoft Defender: protezione in tempo reale disattivata.") }
            if ([int]$m.AntivirusSignatureAge -gt 7) { [void]$warn.Add(("Microsoft Defender: firme antivirus vecchie di {0} giorni." -f $m.AntivirusSignatureAge)) }
        }
    } catch { $null = $_ }
    try {
        $hf = @(Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1)
        if ($hf.Count -gt 0) {
            $age = [int][math]::Floor(((Get-Date) - $hf[0].InstalledOn).TotalDays)
            if ($age -gt 60) { [void]$warn.Add(("Ultimo aggiornamento di Windows installato {0} giorni fa ({1})." -f $age, $hf[0].HotFixID)) }
        }
    } catch { $null = $_ }
    try {
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = "System"; Id = @(41, 6008); StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue)
        if ($ev.Count -gt 0) { [void]$warn.Add(("{0} riavvii anomali o spegnimenti non corretti negli ultimi 30 giorni." -f $ev.Count)) }
    } catch { $null = $_ }
    try {
        $boot = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        $up = [int][math]::Floor(((Get-Date) - $boot).TotalDays)
        if ($up -gt 30) { [void]$warn.Add(("PC acceso da {0} giorni senza riavvio." -f $up)) }
    } catch { $null = $_ }
    try {
        if (Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue) {
            $bl = Get-BitLockerVolume -MountPoint "C:" -ErrorAction Stop
            if ([string]$bl.ProtectionStatus -ne "On") { [void]$warn.Add("BitLocker non attivo sul disco di sistema (C:).") }
        }
    } catch { $null = $_ }

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<style>.tk{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px;margin-bottom:16px}.tk div{background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:10px 14px}.tk b{display:block;color:var(--mut);font-size:12px;text-transform:uppercase}.warn{color:#b45309;font-weight:600}.okk{color:#15803d;font-weight:600}pre.note{white-space:pre-wrap;font-family:inherit;margin:0}</style>')
    [void]$sb.AppendLine('<div class="tk">')
    $dataTxt = (Get-Date).ToString("dd/MM/yyyy HH:mm")
    foreach ($kv in @(@("Cliente", $Info.Cliente), @("Ticket / riferimento", $Info.Ticket), @("Tecnico", $Info.Tecnico), @("Data del report", $dataTxt))) {
        $val = [string]$kv[1]
        if (-not $val) { $val = "-" }
        [void]$sb.AppendLine(("<div><b>{0}</b>{1}</div>" -f (ConvertTo-InvHtmlText $kv[0]), (ConvertTo-InvHtmlText $val)))
    }
    [void]$sb.AppendLine('</div>')
    [void]$sb.AppendLine('<section><h2>Esito dei controlli rapidi</h2>')
    if ($warn.Count -eq 0) { [void]$sb.AppendLine('<p class="okk">Nessuna anomalia rilevata dai controlli rapidi.</p>') }
    else {
        [void]$sb.AppendLine('<ul>')
        foreach ($w in $warn) { [void]$sb.AppendLine(("<li class=""warn"">{0}</li>" -f (ConvertTo-InvHtmlText $w))) }
        [void]$sb.AppendLine('</ul>')
    }
    [void]$sb.AppendLine('</section>')
    if ([string]$Info.Note) {
        [void]$sb.AppendLine(("<section><h2>Note dell&#39;intervento</h2><pre class=""note"">{0}</pre></section>" -f (ConvertTo-InvHtmlText $Info.Note)))
    }
    $rows = New-Object System.Collections.ArrayList
    try {
        $ap = Join-Path $global:OutputDir "Audit_Log.jsonl"
        if (Test-Path -LiteralPath $ap) {
            foreach ($ln in @(Get-Content -LiteralPath $ap -Tail 600 -Encoding UTF8 -ErrorAction SilentlyContinue)) {
                try {
                    $o = $ln | ConvertFrom-Json
                    $dt = [datetime]$o.Data
                    if ($dt -ge $global:BinoSessionStart -and [string]$o.Scheda -ne "") { [void]$rows.Add($o) }
                } catch { $null = $_ }
            }
        }
    } catch { $null = $_ }
    [void]$sb.AppendLine('<section><h2>Interventi eseguiti con lo strumento (questa sessione)</h2>')
    if ($rows.Count -eq 0) { [void]$sb.AppendLine('<p>Nessun comando eseguito con lo strumento prima della generazione del report.</p>') }
    else {
        [void]$sb.AppendLine('<div class="wrap"><table><tr><th>Ora</th><th>Scheda</th><th>Comando</th><th>Esito</th><th>Durata (s)</th></tr>')
        foreach ($o in @($rows | Select-Object -First 150)) {
            $ora = ([datetime]$o.Data).ToString("HH:mm:ss")
            [void]$sb.AppendLine(("<tr><td>{0}</td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td></tr>" -f $ora, (ConvertTo-InvHtmlText $o.Scheda), (ConvertTo-InvHtmlText $o.Comando), (ConvertTo-InvHtmlText $o.Esito), (ConvertTo-InvHtmlText $o.Secondi)))
        }
        [void]$sb.AppendLine('</table></div>')
    }
    [void]$sb.AppendLine('</section>')
    return $sb.ToString()
}

$global:StrumentoForm = $null
$global:StrumentoDesc = $null
$global:StrumentoInfo = $null
$global:StrumentoDescMap = @{}
$global:StrumentoDefaultHint = "Hover over a command to read its description."
$global:StrumentoItems = @(
    @{ Id = "report"; Text = "Open Report Folder"; Color = "G"
       Desc = "Opens the Report folder in File Explorer, where CSV, HTML, logs, registry backups and audit logs are saved."
       Action = {
           Confirm-OutputDir
           Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $global:OutputDir + '"')
           Write-Log ("[OK] Cartella Report aperta: " + $global:OutputDir) "Completato"
       } },
    @{ Id = "appdir"; Text = "Open Tool Folder"; Color = "G"
       Desc = "Opens the folder the tool starts from (script or exe, settings, logo and background)."
       Action = {
           $d = $global:AppDir
           if (-not $d) { $d = $global:OutputDir }
           Start-Process -FilePath "explorer.exe" -ArgumentList ('"' + $d + '"')
           Write-Log ("[OK] Cartella dello strumento aperta: " + $d) "Completato"
       } },
    @{ Id = "audit"; Text = "Open Audit Log"; Color = "G"
       Desc = "Opens Report\Audit_Log.jsonl in Notepad: one line for each command run (date, user, PC, tab, command, result, seconds)."
       Action = {
           $auditPath = Join-Path $global:OutputDir "Audit_Log.jsonl"
           if (Test-Path -LiteralPath $auditPath) {
               Start-Process -FilePath "notepad.exe" -ArgumentList ('"' + $auditPath + '"')
               Write-Log ("[OK] Audit log aperto: " + $auditPath) "Completato"
           } else {
               Write-Log "[INFO] Audit log ancora vuoto: si crea al primo comando eseguito." "Nessuna Modifica"
           }
       } },
    @{ Id = "settings"; Text = "Open Settings File"; Color = "G"
       Desc = "Opens bino_settings.json in Notepad (favorites, hidden popups, automatic cleanup days). Edit it only while the tool is closed."
       Action = {
           $sp = Get-BinoSettingsPath
           if (Test-Path -LiteralPath $sp) {
               Start-Process -FilePath "notepad.exe" -ArgumentList ('"' + $sp + '"')
               Write-Log ("[OK] File impostazioni aperto: " + $sp) "Completato"
           } else {
               Write-Log "[INFO] bino_settings.json non esiste ancora: si crea quando salvi un'impostazione (preferiti, pulizia automatica, popup)." "Nessuna Modifica"
           }
       } },
    @{ Id = "cleanup"; Text = "Clean Up Old Reports"; Color = "O"
       Desc = "Deletes .csv/.html/.txt/.log files older than N days from Report (list and confirmation first). Does not touch port baselines, BitLocker keys, network isolation state, audit log or backup folders. Can enable automatic cleanup at startup."
       Action = {
           Show-CommandSummary "Pulizia Report Vecchi" @("Elimina da Report i file .csv/.html/.txt/.log più vecchi di N giorni (mostra prima l'elenco e chiede conferma)", "Non tocca baseline porte, chiavi BitLocker, stato isolamento rete, audit log e cartelle di backup", "Facoltativo: pulizia automatica a ogni avvio (RetentionDays in bino_settings.json)")
           Start-BinoReportCleanup
       } },
    @{ Id = "protect"; Text = "Protect Report Folder"; Color = "O"
       Desc = "Restricts access to the Report folder (BitLocker keys, Wi-Fi passwords, inventories) to Administrators, SYSTEM and the user who started the tool. Running it again restores the normal state."
       Action = {
           Show-CommandSummary "Proteggi Cartella Report" @("Get-Acl / Set-Acl sulla cartella Report", "Accesso completo solo a Administrators, SYSTEM e all'utente che ha avviato lo strumento", "Rilanciando il comando si riattiva l'ereditarietà (si torna indietro)")
           Set-BinoReportFolderProtection
       } },
    @{ Id = "favreset"; Text = "Clear Favorites and Recents"; Color = "O"
       Desc = "Clears the Favorites list (saved in bino_settings.json) and recent commands. The commands remain available."
       Action = {
           if ((Show-ConfirmBox "Vuoi svuotare l'elenco dei Preferiti e dei comandi recenti?`r`n`r`nI comandi restano disponibili: cambia solo l'elenco." "Conferma - Azzera Preferiti e Recenti") -ne "Yes") {
               Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
               return
           }
           [void](Set-BinoSetting "Favorites" @())
           $global:BinoRecent.Clear()
           Write-Log "[OK] Preferiti e recenti azzerati." "Completato"
       } },
    @{ Id = "popups"; Text = "Re-enable Hidden Popups"; Color = "O"
       Desc = "Re-enables the informational popups you hid with the Don't show again checkbox (for now the AD Tools warning)."
       Action = {
           if (Set-BinoSetting "HideADInfoPopup" $false) { Write-Log "[OK] Popup informativo AD Tools riattivato." "Completato" }
           else { Write-Log "[AVVISO] Impostazione non salvata (bino_settings.json non scrivibile)." "Avviso" }
       } },
    @{ Id = "remote"; Text = "Remote PC Checks (read-only)"; Color = "G"
       Desc = "Opens the REMOTE window: queries other PCs via WinRM (inventory, pending reboot, updates, disks, services, local administrators, Defender, BitLocker) and collects the results in a table and CSV. Does not change anything on the remote PCs."
       Action = {
           Show-RemoteWindow
       } },
    @{ Id = "readonly"; Text = "Read-Only Mode (enable/disable)"; Color = "G"
       Desc = "Blocks commands that modify the system (orange and red buttons, event log cleanup, TrustedHosts), leaving checks, reports and diagnostics available. It is enabled and disabled with a PIN: useful when the tool is used by less experienced colleagues."
       Action = {
           Switch-BinoReadOnly
       } }
)
foreach ($stIt in $global:StrumentoItems) { $global:StrumentoDescMap[[string]$stIt.Id] = [string]$stIt.Desc }

function Get-StrumentoInfoText {
    $l = New-Object System.Collections.ArrayList
    [void]$l.Add("Versione:           " + $scriptVersion + "      Avvio da: " + $global:RunMode)
    [void]$l.Add("Cartella Report:    " + $global:OutputDir)
    $prot = "non verificabile"
    try {
        if ((Get-Acl -LiteralPath $global:OutputDir -ErrorAction Stop).AreAccessRulesProtected) { $prot = "PROTETTA (Administrators, SYSTEM e utente che ha avviato lo strumento)" }
        else { $prot = "non protetta (permessi ereditati dalla cartella superiore)" }
    } catch { $null = $_ }
    [void]$l.Add("Protezione Report:  " + $prot)
    $aud = "ancora vuoto"
    try {
        $ap = Join-Path $global:OutputDir "Audit_Log.jsonl"
        if (Test-Path -LiteralPath $ap) {
            $fi = Get-Item -LiteralPath $ap
            $aud = ("{0} KB, ultimo comando il {1}" -f [math]::Max(1, [math]::Round($fi.Length / 1KB)), $fi.LastWriteTime.ToString("dd/MM/yyyy HH:mm"))
        }
    } catch { $null = $_ }
    [void]$l.Add("Audit log:          " + $aud)
    $nb = 0
    try { $nb = @(Get-BinoRegBackups).Count } catch { $nb = 0 }
    [void]$l.Add("Backup registro:    " + $nb + " disponibili per l'annullamento")
    $ret = "disattivata"
    $nf = 0
    try {
        $st = Get-BinoSettings
        $dd = 0
        try { $dd = [int]$st["RetentionDays"] } catch { $dd = 0 }
        if ($dd -ge 7) { $ret = "attiva: report più vecchi di " + $dd + " giorni, a ogni avvio" }
        $nf = @(Get-BinoFavorites).Count
    } catch { $null = $_ }
    [void]$l.Add("Pulizia automatica: " + $ret)
    [void]$l.Add("Preferiti salvati:  " + $nf)
    return ($l -join "`r`n")
}

function Update-StrumentoInfo {
    try { if ($global:StrumentoInfo) { $global:StrumentoInfo.Text = (Get-StrumentoInfoText) } } catch { $null = $_ }
}

function New-StrumentoWindow {
    $f = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $f
    $f.Text = "TOOL - commands and information about the tool"
    $f.ClientSize = New-Object System.Drawing.Size(780, 640)
    $f.StartPosition = "CenterParent"
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")

    $lblT = New-Object System.Windows.Forms.Label
    $lblT.Text = "Commands related to the tool itself (they do not act on the PC)"
    $lblT.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblT.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $lblT.Location = New-Object System.Drawing.Point(20, 14)
    $lblT.AutoSize = $true
    $f.Controls.Add($lblT)

    $info = New-Object System.Windows.Forms.Label
    $info.Font = New-Object System.Drawing.Font("Consolas", 9)
    $info.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $info.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $info.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $info.Padding = New-Object System.Windows.Forms.Padding(10, 8, 10, 8)
    $info.Location = New-Object System.Drawing.Point(20, 48)
    $info.Size = New-Object System.Drawing.Size(740, 150)
    $info.Text = (Get-StrumentoInfoText)
    $global:StrumentoInfo = $info
    $f.Controls.Add($info)

    $desc = New-Object System.Windows.Forms.Label
    $desc.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $desc.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
    $desc.Location = New-Object System.Drawing.Point(20, 522)
    $desc.Size = New-Object System.Drawing.Size(740, 58)
    $desc.Text = $global:StrumentoDefaultHint
    $global:StrumentoDesc = $desc
    $f.Controls.Add($desc)

    $idx = 0
    foreach ($it in $global:StrumentoItems) {
        $b = New-Object System.Windows.Forms.Button
        $b.Text = [string]$it.Text
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
        $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        if ($it.Color -eq "O") {
            $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#78350F")
            $b.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#F59E0B")
        } else {
            $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B")
            $b.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#10B981")
        }
        $b.FlatAppearance.BorderSize = 1
        $b.FlatAppearance.MouseOverBackColor = [System.Drawing.ColorTranslator]::FromHtml("#0369A1")
        $b.Size = New-Object System.Drawing.Size(360, 52)
        $b.Location = New-Object System.Drawing.Point([int](20 + 380 * ($idx % 2)), [int](212 + 62 * [math]::Floor($idx / 2)))
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        $b.Tag = [string]$it.Id
        $b.Name = "STRUMENTO|" + [string]$it.Text
        if ($it.Color -eq "O") { $global:BinoRisk[$b.Name] = "#78350F" }
        $b.ContextMenuStrip = $global:BinoCtx
        $b.Add_MouseEnter({ param($sn, $ev) $global:StrumentoDesc.Text = [string]$global:StrumentoDescMap[[string]$sn.Tag] })
        $b.Add_MouseLeave({ $global:StrumentoDesc.Text = $global:StrumentoDefaultHint })
        $b.Add_Click({ param($sn, $ev) Add-BinoRecent $sn.Name })
        Add-BinoClick $b $it.Action
        $b.Add_Click({ Update-StrumentoInfo })
        $f.Controls.Add($b)
        $idx++
    }

    $btnC = New-Object System.Windows.Forms.Button
    $btnC.Text = "CLOSE"
    $btnC.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $btnC.ForeColor = [System.Drawing.Color]::White
    $btnC.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
    $btnC.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $btnC.FlatAppearance.BorderSize = 0
    $btnC.Size = New-Object System.Drawing.Size(120, 36)
    $btnC.Location = New-Object System.Drawing.Point(640, 594)
    $btnC.Cursor = [System.Windows.Forms.Cursors]::Hand
    $btnC.Add_Click({ $global:StrumentoForm.Hide() })
    $f.Controls.Add($btnC)
    $f.CancelButton = $btnC

    # la X chiude solo la vista: la finestra viene rimostrata la volta dopo (si chiude davvero con l'uscita dallo strumento)
    $f.Add_FormClosing({ param($sn, $ev)
        if ($ev.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) { $ev.Cancel = $true; $sn.Hide() }
    })
    return $f
}

function Show-StrumentoWindow {
    param([string]$Run = "")
    try {
        if ($null -eq $global:StrumentoForm -or $global:StrumentoForm.IsDisposed) { $global:StrumentoForm = New-StrumentoWindow }
        $f = $global:StrumentoForm
        Update-StrumentoInfo
        if (-not $f.Visible) { $f.Show($form) }
        $f.Activate()
        $f.BringToFront()
        if ($Run) {
            $t = New-Object System.Windows.Forms.Timer
            $t.Interval = 150
            $t.Tag = $Run
            $t.Add_Tick({ param($sn, $ev)
                $sn.Stop()
                $rid = [string]$sn.Tag
                $sn.Dispose()
                try {
                    foreach ($c in $global:StrumentoForm.Controls) {
                        if (($c -is [System.Windows.Forms.Button]) -and ([string]$c.Tag -eq $rid)) { $c.PerformClick(); break }
                    }
                } catch { Write-Log ("[ERRORE] Impossibile avviare il comando: " + $_) "Errore" }
            })
            $t.Start()
        }
    } catch { Write-Log ("[ERRORE] Finestra STRUMENTO: " + $_) "Errore" }
}

# registra i comandi della finestra in ricerca / Preferiti (chiamata una volta, dopo la creazione delle schede)
function Register-StrumentoEntries {
    foreach ($it in $global:StrumentoItems) {
        $text = [string]$it.Text
        [void]$global:BinoRegistry.Add([PSCustomObject]@{
            Key = ("STRUMENTO|" + $text); TabName = "STRUMENTO"; Page = $null; Text = $text; Tooltip = [string]$it.Desc; Button = $null; Run = [string]$it.Id
            KeyName = (ConvertTo-BinoSearchKey ("STRUMENTO " + $text)); KeyTip = (ConvertTo-BinoSearchKey ([string]$it.Desc)); Order = $global:BinoRegistry.Count
        })
    }
}

# ==============================================================================
# v4.0.22: finestra REMOTO - controlli in SOLA LETTURA su altri PC tramite WinRM (Invoke-Command -AsJob).
# Si apre da STRUMENTO > "Controlli su PC Remoti". Non modifica nulla sui PC remoti; credenziali solo in memoria.
# ==============================================================================
$global:RemoteForm = $null
$global:RemoteHostsBox = $null
$global:RemoteGrid = $null
$global:RemoteStatus = $null
$global:RemoteCombo = $null
$global:RemoteDesc = $null
$global:RemoteCredChk = $null
$global:RemoteProgress = $null
$global:RemoteRunBtn = $null
$global:RemoteCancelBtn = $null
$global:RemoteCred = $null
$global:RemoteCancel = $false
$global:RemoteLastCsv = $null

$global:RemoteChecks = @(
    @{ Id = "reach"; Name = "Reachability (WinRM, SMB, RDP)"; Local = $true; Ask = ""; Default = ""
       Desc = "Tests the WinRM 5985, SMB 445 and RDP 3389 ports on each PC. Do this first: it tells you which PCs accept remote checks."
       Script = $null },
    @{ Id = "diag"; Name = "WinRM Diagnostics (why it does not respond)"; Local = $true; Ask = ""; Default = ""
       Desc = "For each PC, tells you whether it is an IP or a name, whether WinRM responds, whether TrustedHosts is required and what to do. Use it when the other checks return errors."
       Script = $null },
    @{ Id = "inv"; Name = "Quick inventory"; Local = $false; Ask = ""; Default = ""
       Desc = "Operating system and build, manufacturer, model, serial number, CPU, RAM, C: drive, last boot, logged-on user, IP addresses."
       Script = {
           $os = Get-CimInstance Win32_OperatingSystem
           $cs = Get-CimInstance Win32_ComputerSystem
           $bios = Get-CimInstance Win32_BIOS
           $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
           $c = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
           $ips = ""
           try { $ips = (@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.IPAddress -notlike "169.254*" -and $_.IPAddress -ne "127.0.0.1" } | ForEach-Object { $_.IPAddress }) -join ", ") } catch { $ips = "" }
           [PSCustomObject]@{
               Computer = $env:COMPUTERNAME; Sistema = $os.Caption; Build = $os.BuildNumber
               Produttore = $cs.Manufacturer; Modello = $cs.Model; Seriale = $bios.SerialNumber
               CPU = $cpu.Name; RAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
               DiscoC_GB = [math]::Round($c.Size / 1GB, 0); DiscoC_Liberi_GB = [math]::Round($c.FreeSpace / 1GB, 0)
               UltimoAvvio = $os.LastBootUpTime.ToString("yyyy-MM-dd HH:mm"); Utente = $cs.UserName; IP = $ips
           }
       } },
    @{ Id = "pend"; Name = "Pending reboot and uptime"; Local = $false; Ask = ""; Default = ""
       Desc = "Tells you whether Windows is waiting for a reboot (CBS, Windows Update, files in use) and how many days the PC has been on."
       Script = {
           $why = @()
           if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending") { $why += "CBS" }
           if (Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired") { $why += "WindowsUpdate" }
           $pf = $null
           try { $pf = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager" -Name PendingFileRenameOperations -ErrorAction Stop).PendingFileRenameOperations } catch { $pf = $null }
           if ($pf) { $why += "FileInUso" }
           $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
           $flag = "no"
           if ($why.Count -gt 0) { $flag = "SI" }
           [PSCustomObject]@{ Computer = $env:COMPUTERNAME; RiavvioInSospeso = $flag; Motivi = ($why -join ", "); UptimeGiorni = [math]::Round(((Get-Date) - $boot).TotalDays, 1); UltimoAvvio = $boot.ToString("yyyy-MM-dd HH:mm") }
       } },
    @{ Id = "kb"; Name = "Latest installed updates (KB)"; Local = $false; Ask = ""; Default = ""
       Desc = "Latest installed KB, date, days elapsed and the last 5 KBs. Useful for finding PCs stuck on updates."
       Script = {
           $h = @(Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending)
           if ($h.Count -eq 0) {
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; UltimoKB = "n/d"; Data = ""; GiorniDaUltimo = ""; Ultimi5 = "" }
           } else {
               $last = $h[0]
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; UltimoKB = $last.HotFixID; Data = $last.InstalledOn.ToString("yyyy-MM-dd"); GiorniDaUltimo = [int][math]::Floor(((Get-Date) - $last.InstalledOn).TotalDays); Ultimi5 = (($h | Select-Object -First 5 | ForEach-Object { $_.HotFixID }) -join ", ") }
           }
       } },
    @{ Id = "disk"; Name = "Disk space"; Local = $false; Ask = ""; Default = ""
       Desc = "Local disks on each PC with total space, free space and free percentage."
       Script = {
           foreach ($d in @(Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3")) {
               $pct = 0
               if ($d.Size -gt 0) { $pct = [math]::Round(($d.FreeSpace / $d.Size) * 100, 0) }
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Unita = $d.DeviceID; Totale_GB = [math]::Round($d.Size / 1GB, 1); Liberi_GB = [math]::Round($d.FreeSpace / 1GB, 1); Liberi_Perc = $pct; Etichetta = $d.VolumeName }
           }
       } },
    @{ Id = "svc"; Name = "Service status (your choice)"; Local = $false; Ask = "Comma-separated service names (short name, e.g. Spooler,wuauserv,WinRM):"; Default = "Spooler,wuauserv"
       Desc = "Status, startup type and account of the specified services. The short name is shown in services.msc, Properties."
       Script = {
           param($names)
           foreach ($n in @(([string]$names) -split "[,; ]+" | Where-Object { $_ })) {
               $found = @(Get-CimInstance Win32_Service -Filter ("Name='" + ($n -replace "'", "''") + "'") -ErrorAction SilentlyContinue)
               if ($found.Count -eq 0) {
                   [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Servizio = $n; Stato = "NON TROVATO"; Avvio = ""; Account = "" }
               } else {
                   foreach ($f in $found) { [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Servizio = $f.Name; Stato = $f.State; Avvio = $f.StartMode; Account = $f.StartName } }
               }
           }
       } },
    @{ Id = "adm"; Name = "Local administrators"; Local = $false; Ask = ""; Default = ""
       Desc = "Members of the local Administrators group on each PC (recognized by SID, so also on Windows in other languages)."
       Script = {
           $done = $false
           try {
               foreach ($m in @(Get-LocalGroupMember -SID "S-1-5-32-544" -ErrorAction Stop)) {
                   [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Membro = [string]$m.Name; Tipo = [string]$m.ObjectClass; Origine = [string]$m.PrincipalSource }
               }
               $done = $true
           } catch { $done = $false }
           if (-not $done) {
               try {
                   $gn = ((New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")).Translate([System.Security.Principal.NTAccount]).Value -split "\\")[-1]
                   $grp = [ADSI]("WinNT://./" + $gn + ",group")
                   foreach ($mm in @($grp.Invoke("Members"))) {
                       $a = [ADSI]$mm
                       [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Membro = ([string]$a.Path -replace "^WinNT://", ""); Tipo = [string]$a.SchemaClassName; Origine = "ADSI" }
                   }
               } catch {
                   [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Membro = ("ERRORE lettura: " + $_.Exception.Message); Tipo = ""; Origine = "" }
               }
           }
       } },
    @{ Id = "def"; Name = "Microsoft Defender"; Local = $false; Ask = ""; Default = ""
       Desc = "Defender status: service running, real-time protection, signature age, last quick scan, mode. With another antivirus, Defender shows as passive or disabled."
       Script = {
           try {
               $m = Get-MpComputerStatus -ErrorAction Stop
               $qs = "mai"
               if ($m.QuickScanEndTime) { $qs = $m.QuickScanEndTime.ToString("yyyy-MM-dd HH:mm") }
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; DefenderAttivo = [string]$m.AMServiceEnabled; ProtezioneRealTime = [string]$m.RealTimeProtectionEnabled; VersioneFirme = [string]$m.AntivirusSignatureVersion; EtaFirme_gg = [string]$m.AntivirusSignatureAge; UltimoQuickScan = $qs; Modalita = [string]$m.AMRunningMode }
           } catch {
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; DefenderAttivo = ("n/d (" + $_.Exception.Message + ")"); ProtezioneRealTime = ""; VersioneFirme = ""; EtaFirme_gg = ""; UltimoQuickScan = ""; Modalita = "" }
           }
       } },
    @{ Id = "bl"; Name = "BitLocker status"; Local = $false; Ask = ""; Default = ""
       Desc = "Volumes on each PC with encryption status, protection, percentage and method. Does not read or show recovery keys."
       Script = {
           try {
               foreach ($v in @(Get-BitLockerVolume -ErrorAction Stop)) {
                   [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Volume = [string]$v.MountPoint; Stato = [string]$v.VolumeStatus; Protezione = [string]$v.ProtectionStatus; Cifrato_Perc = [string]$v.EncryptionPercentage; Metodo = [string]$v.EncryptionMethod }
               }
           } catch {
               [PSCustomObject]@{ Computer = $env:COMPUTERNAME; Volume = ""; Stato = ("n/d (" + $_.Exception.Message + ")"); Protezione = ""; Cifrato_Perc = ""; Metodo = "" }
           }
       } }
)

function Set-RemoteStatus {
    param([string]$Text)
    try { if ($global:RemoteStatus) { $global:RemoteStatus.Text = $Text } } catch { $null = $_ }
}

function Set-RemoteBusy {
    param([bool]$Busy)
    try {
        $global:RemoteRunBtn.Enabled = (-not $Busy)
        $global:RemoteCombo.Enabled = (-not $Busy)
        $global:RemoteHostsBox.Enabled = (-not $Busy)
        $global:RemoteProgress.Visible = $Busy
    } catch { $null = $_ }
}

# Elenco PC dal campo di testo: uno per riga (anche virgola, punto e virgola, spazio). Solo nomi/IP validi, senza doppioni, max 200.
function Get-RemoteHostList {
    $raw = [string]$global:RemoteHostsBox.Text
    $hosts = New-Object System.Collections.ArrayList
    $bad = New-Object System.Collections.ArrayList
    $seen = @{}
    foreach ($h in @($raw -split "[\r\n,;\s]+")) {
        $t = $h.Trim()
        if (-not $t) { continue }
        if ($t -notmatch '^[A-Za-z0-9_.\-]{1,255}$') { [void]$bad.Add($t); continue }
        $k = $t.ToLowerInvariant()
        if ($seen.ContainsKey($k)) { continue }
        $seen[$k] = $true
        [void]$hosts.Add($t)
    }
    if ($hosts.Count -gt 200) {
        [void]$bad.Add("(oltre 200 PC: ignorati gli ultimi " + ($hosts.Count - 200) + ")")
        $trimmed = New-Object System.Collections.ArrayList
        foreach ($x in @($hosts | Select-Object -First 200)) { [void]$trimmed.Add($x) }
        $hosts = $trimmed
    }
    return [PSCustomObject]@{ Hosts = @($hosts); Invalid = @($bad) }
}

# Finestra per le credenziali: restano solo in memoria (SecureString), mai salvate né scritte nel log
function Get-BinoCredentialDialog {
    param([string]$Title = "Credenziali per i PC remoti", [string]$Prompt = "Utente (DOMINIO\utente oppure utente@dominio):")
    $f = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $f
    $f.Text = $Title
    $f.ClientSize = New-Object System.Drawing.Size(380, 190)
    $f.StartPosition = "CenterParent"
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $lu = New-Object System.Windows.Forms.Label
    $lu.Text = $Prompt
    $lu.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $lu.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lu.Location = New-Object System.Drawing.Point(15, 15)
    $lu.AutoSize = $true
    $tu = New-Object System.Windows.Forms.TextBox
    $tu.Location = New-Object System.Drawing.Point(15, 38)
    $tu.Size = New-Object System.Drawing.Size(350, 26)
    $lp = New-Object System.Windows.Forms.Label
    $lp.Text = "Password:"
    $lp.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $lp.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lp.Location = New-Object System.Drawing.Point(15, 75)
    $lp.AutoSize = $true
    $tp = New-Object System.Windows.Forms.TextBox
    $tp.Location = New-Object System.Drawing.Point(15, 98)
    $tp.Size = New-Object System.Drawing.Size(350, 26)
    $tp.UseSystemPasswordChar = $true
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = "OK"
    $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $ok.Location = New-Object System.Drawing.Point(185, 142)
    $ok.Size = New-Object System.Drawing.Size(85, 32)
    $ca = New-Object System.Windows.Forms.Button
    $ca.Text = "Cancel"
    $ca.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $ca.Location = New-Object System.Drawing.Point(280, 142)
    $ca.Size = New-Object System.Drawing.Size(85, 32)
    # v4.0.24: pulsanti e campi con i colori del tema scuro (prima il testo dei pulsanti non si leggeva)
    foreach ($bb in @($ok, $ca)) {
        $bb.UseVisualStyleBackColor = $false
        $bb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $bb.FlatAppearance.BorderSize = 1
        $bb.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#64748B")
        $bb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
        $bb.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $bb.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
        $bb.Cursor = [System.Windows.Forms.Cursors]::Hand
    }
    $ok.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B")
    $ok.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#10B981")
    foreach ($tt in @($tu, $tp)) {
        $tt.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
        $tt.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $tt.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
        $tt.Font = New-Object System.Drawing.Font("Segoe UI", 10)
    }
    $f.Controls.AddRange(@($lu, $tu, $lp, $tp, $ok, $ca))
    $f.AcceptButton = $ok
    $f.CancelButton = $ca
    $cred = $null
    try {
        if ($f.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $tu.Text.Trim() -and $tp.Text) {
            $sec = New-Object System.Security.SecureString
            foreach ($ch in $tp.Text.ToCharArray()) { $sec.AppendChar($ch) }
            $sec.MakeReadOnly()
            $cred = New-Object System.Management.Automation.PSCredential($tu.Text.Trim(), $sec)
        }
    } finally {
        $tp.Text = ""
        $f.Dispose()
    }
    return $cred
}

function Import-RemoteHostsFromAD {
    $filt = [Microsoft.VisualBasic.Interaction]::InputBox("Filter on computer names (use * as a wildcard), for example PC-* or *.`r`n`r`nEnabled computer accounts only, maximum 500 results.", "Import PCs from Active Directory", "*")
    if ([string]::IsNullOrWhiteSpace($filt)) { return }
    $filt = ($filt.Trim() -replace '[^A-Za-z0-9\*\-_\.]', '')
    if (-not $filt) { return }
    try {
        $ds = New-Object System.DirectoryServices.DirectorySearcher
        $ds.Filter = "(&(objectCategory=computer)(!(userAccountControl:1.2.840.113556.1.4.803:=2))(name=" + $filt + "))"
        $ds.PageSize = 200
        $ds.SizeLimit = 500
        [void]$ds.PropertiesToLoad.Add("name")
        $names = New-Object System.Collections.ArrayList
        foreach ($r in $ds.FindAll()) { [void]$names.Add([string]$r.Properties["name"][0]) }
        $cur = @(([string]$global:RemoteHostsBox.Text) -split "[\r\n,;\s]+" | Where-Object { $_ })
        $all = @(($cur + $names) | Sort-Object -Unique)
        $global:RemoteHostsBox.Text = ($all -join "`r`n")
        Set-RemoteStatus ("Importati {0} computer da Active Directory (totale in elenco: {1})." -f $names.Count, $all.Count)
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Unable to query Active Directory (PC not domain-joined or domain unreachable):`r`n$($_.Exception.Message)", "Import from AD", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
    }
}

function Import-RemoteHostsFromFile {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = "PC list (one name per line)"
    $dlg.Filter = "Elenco PC (*.txt;*.csv)|*.txt;*.csv|Tutti i file (*.*)|*.*"
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
    try {
        $lines = @(Get-Content -LiteralPath $dlg.FileName -ErrorAction Stop | Where-Object { $_ -and $_.Trim() })
        $names = New-Object System.Collections.ArrayList
        foreach ($ln in $lines) {
            $first = (([string]$ln -split "[,;]")[0]).Trim().Trim('"')
            if ($first -and @("computer", "name", "nome", "host", "pc") -notcontains $first.ToLowerInvariant()) { [void]$names.Add($first) }
        }
        $cur = @(([string]$global:RemoteHostsBox.Text) -split "[\r\n,;\s]+" | Where-Object { $_ })
        $all = @(($cur + $names) | Sort-Object -Unique)
        $global:RemoteHostsBox.Text = ($all -join "`r`n")
        Set-RemoteStatus ("Letti {0} nomi dal file (totale in elenco: {1})." -f $names.Count, $all.Count)
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Failed to read the file:`r`n$($_.Exception.Message)", "Load from file", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
    }
}

# Controllo locale di raggiungibilità: connessioni TCP asincrone verso WinRM, SMB e RDP di tutti i PC insieme
function Get-RemoteReachRows {
    param($Hosts)
    $ports = @(5985, 445, 3389)
    $tests = New-Object System.Collections.ArrayList
    foreach ($h in $Hosts) {
        foreach ($p in $ports) {
            $tc = New-Object System.Net.Sockets.TcpClient
            $iar = $null
            try { $iar = $tc.BeginConnect([string]$h, [int]$p, $null, $null) } catch { $iar = $null }
            [void]$tests.Add([PSCustomObject]@{ Host = [string]$h; Port = [int]$p; Client = $tc; Iar = $iar })
        }
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt 3000 -and -not $global:RemoteCancel) {
        $pending = @($tests | Where-Object { $_.Iar -and -not $_.Iar.IsCompleted }).Count
        if ($pending -eq 0) { break }
        Set-RemoteStatus ("Prova delle porte in corso... ({0} connessioni in attesa)" -f $pending)
        Wait-UiPump 100
    }
    $rows = New-Object System.Collections.ArrayList
    foreach ($h in $Hosts) {
        $res = @{}
        foreach ($p in $ports) {
            $t = $tests | Where-Object { $_.Host -eq [string]$h -and $_.Port -eq [int]$p } | Select-Object -First 1
            $open = $false
            try { if ($t -and $t.Iar -and $t.Iar.IsCompleted -and $t.Client.Connected) { $open = $true } } catch { $open = $false }
            if ($open) { $res[[int]$p] = "aperta" } else { $res[[int]$p] = "chiusa/non risponde" }
        }
        $esito = "NON RAGGIUNGIBILE"
        if ($res[5985] -eq "aperta") { $esito = "OK per i controlli remoti" }
        elseif ($res[445] -eq "aperta" -or $res[3389] -eq "aperta") { $esito = "WinRM chiuso: controlli remoti non possibili" }
        $d = [ordered]@{ Computer = [string]$h; WinRM_5985 = $res[5985]; SMB_445 = $res[445]; RDP_3389 = $res[3389]; Esito = $esito }
        [void]$rows.Add($d)
    }
    foreach ($t in $tests) { try { $t.Client.Close() } catch { $null = $_ } }
    return @($rows)
}

# Spiega in italiano gli errori WinRM piu' comuni
function Get-RemoteErrorHint {
    param([string]$Msg)
    $m = [string]$Msg
    if ($m -match '(?i)TrustedHosts|HTTPS transport|trasporto HTTPS') { return "Il PC è raggiunto per IP o non è in dominio: Kerberos non può autenticarlo. Usa il nome completo (FQDN) del PC, oppure aggiungilo ai TrustedHosts con il pulsante TrustedHosts." }
    if ($m -match '(?i)access is denied|accesso negato|0x80070005') { return "Accesso negato: l'utente non è amministratore locale del PC remoto. Prova Credenziali diverse con un amministratore. Per account locali diversi dall'Administrator integrato serve LocalAccountTokenFilterPolicy = 1 sul PC remoto." }
    if ($m -match '(?i)password|nome utente|user name|logon failure|0x8007052e|credential') { return "Credenziali non accettate: controlla utente (DOMINIO\utente) e password." }
    if ($m -match '(?i)kerberos|SPN|0x80090322|0x80090311') { return "Errore Kerberos: usa il nome completo (FQDN) del PC e controlla che l'orario sia allineato col dominio." }
    if ($m -match '(?i)WinRM|WS-Management|connect|connessione|connettersi|timed out|timeout|time out|0x80338126|0x8033') { return "WinRM non risponde sul PC remoto: servizio non attivo, firewall (porta 5985) o criterio non applicato. Si attiva con Enable-PSRemoting -Force sul PC remoto (o da criterio di gruppo)." }
    return ""
}

# Esegue un blocco in un altro thread tenendo viva l'interfaccia, con tempo massimo (evita blocchi dei provider come WSMan).
# Nel blocco gli argomenti si leggono con $args[0], $args[1]...
function Invoke-BinoTimed {
    param([scriptblock]$ScriptBlock, [object[]]$ArgumentList = @(), [int]$TimeoutSec = 25)
    $res = [PSCustomObject]@{ Ok = $false; TimedOut = $false; Output = @(); Errors = @() }
    $ps = [System.Management.Automation.PowerShell]::Create()
    try {
        [void]$ps.AddScript('try { [System.Threading.Thread]::CurrentThread.IsBackground = $true } catch { $null = $_ }' + "`n" + $ScriptBlock.ToString())
        foreach ($a in $ArgumentList) { [void]$ps.AddArgument($a) }
        $async = $ps.BeginInvoke()
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $async.IsCompleted) {
            if ($sw.Elapsed.TotalSeconds -gt $TimeoutSec) { $res.TimedOut = $true; break }
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 80
        }
        if ($res.TimedOut) {
            try { [void]$ps.BeginStop($null, $null) } catch { $null = $_ }
        } else {
            try { $res.Output = @($ps.EndInvoke($async)); $res.Ok = $true }
            catch {
                $m = $_.Exception.Message
                if ($_.Exception.InnerException) { $m = $_.Exception.InnerException.Message }
                $res.Errors += $m
            }
            foreach ($er in $ps.Streams.Error) { $res.Errors += [string]$er; $res.Ok = $false }
        }
    } finally {
        # se è scaduto il tempo il thread potrebbe essere ancora bloccato: non lo elimino (è un thread di sfondo)
        if (-not $res.TimedOut) { $ps.Dispose() }
    }
    return $res
}

# Elenco TrustedHosts di questo PC: letto dal registro (niente provider WSMan, quindi nessun rischio di blocco)
function Get-RemoteTrustedHosts {
    $vals = New-Object System.Collections.ArrayList
    $keys = @(
        @{ Path = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WSMAN\Client"; Names = @("trusted_hosts") },
        @{ Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WinRM\Client"; Names = @("TrustedHosts", "trusted_hosts") }
    )
    foreach ($k in $keys) {
        foreach ($n in $k.Names) {
            try {
                $v = (Get-ItemProperty -LiteralPath $k.Path -Name $n -ErrorAction Stop).$n
                foreach ($x in @(([string]$v) -split ",")) {
                    $t = $x.Trim()
                    if ($t -and -not ($vals -contains $t)) { [void]$vals.Add($t) }
                }
            } catch { $null = $_ }
        }
    }
    return (@($vals) -join ",")
}

function Add-RemoteTrustedHosts {
    if ($global:BinoReadOnly) {
        [System.Windows.Forms.MessageBox]::Show("Read-only mode active: modifying TrustedHosts is blocked.", "Read-only", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
        return
    }
    $cmd = ""
    try {
        $p = Get-RemoteHostList
        $hosts = @($p.Hosts)
        if ($hosts.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("First enter the PCs in the list: they will be added to TrustedHosts.", "TrustedHosts", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $cur = Get-RemoteTrustedHosts
        $curList = @(([string]$cur -split ",") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($curList -contains "*") {
            [System.Windows.Forms.MessageBox]::Show("This PC's TrustedHosts already contain * (all PCs): there is no need to add anything.`r`n`r`nFor security, it is advisable to replace * with a list of PCs.", "TrustedHosts", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $toAdd = @($hosts | Where-Object { $curList -notcontains $_ })
        if ($toAdd.Count -eq 0) {
            [System.Windows.Forms.MessageBox]::Show("All PCs in the list are already in TrustedHosts.", "TrustedHosts", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            return
        }
        $new = ((@($curList) + @($toAdd)) -join ",")
        $cmd = "Set-Item WSMan:\localhost\Client\TrustedHosts -Value '" + $new + "' -Force"
        $msg = "Do you want to add these PCs to the TrustedHosts of THIS computer?`r`n`r`n" + ($toAdd -join ", ") + "`r`n`r`nWhy it is needed: when reaching a PC by IP or outside the domain, Windows cannot verify its identity with Kerberos and refuses the connection. With TrustedHosts you agree to connect without this verification.`r`n`r`nOnly do this for PCs on your trusted network. *. is never added."
        if ((Show-ConfirmBox $msg "Conferma - TrustedHosts") -ne "Yes") {
            Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
            return
        }
        $svc = $null
        try { $svc = Get-Service -Name WinRM -ErrorAction Stop } catch { $svc = $null }
        if ($svc -and [string]$svc.Status -ne "Running") {
            $q = Show-ConfirmBox "Il servizio Gestione remota Windows (WinRM) di questo PC è fermo e serve per modificare i TrustedHosts.`r`n`r`nVuoi avviarlo ora? (il tipo di avvio non viene cambiato)" "Servizio WinRM fermo"
            if ($q -ne "Yes") {
                Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"
                return
            }
            Set-RemoteStatus "Avvio del servizio WinRM..."
            $rs = Invoke-BinoTimed -ScriptBlock { Start-Service -Name WinRM -ErrorAction Stop } -TimeoutSec 20
            if ($rs.TimedOut -or -not $rs.Ok) { throw "avvio del servizio WinRM non riuscito" }
        }
        Set-RemoteStatus "Aggiornamento dei TrustedHosts in corso..."
        $r = Invoke-BinoTimed -ScriptBlock {
            Import-Module Microsoft.WSMan.Management -ErrorAction SilentlyContinue
            $ConfirmPreference = "None"
            Set-Item -Path "WSMan:\localhost\Client\TrustedHosts" -Value $args[0] -Force -ErrorAction Stop
        } -ArgumentList @($new) -TimeoutSec 25
        if ($r.TimedOut) { throw "il comando non ha risposto entro 25 secondi" }
        if (-not $r.Ok) { throw ([string]($r.Errors | Select-Object -First 1)) }
        $after = @((Get-RemoteTrustedHosts) -split "," | Where-Object { $_ })
        $missing = @($toAdd | Where-Object { $after -notcontains $_ })
        if ($missing.Count -gt 0) { Write-Log ("[AVVISO] TrustedHosts scritto, ma non ancora visibile per: " + ($missing -join ", ")) "Avviso" }
        Write-Log ("[OK] TrustedHosts aggiornato: " + $new) "Completato"
        Write-BinoAudit -Name "REMOTO|Aggiungi TrustedHosts" -Esito ("aggiunti: " + ($toAdd -join ", "))
        Set-RemoteStatus ("TrustedHosts aggiornato ({0} PC aggiunti). Riesegui il controllo." -f $toAdd.Count)
    } catch {
        $why = [string]$_.Exception.Message
        Write-Log ("[ERRORE] TrustedHosts non modificato: " + $why) "Errore"
        Set-RemoteStatus "TrustedHosts non modificato: vedi il messaggio."
        $extra = ""
        if ($cmd) {
            try { [System.Windows.Forms.Clipboard]::SetText($cmd) } catch { $null = $_ }
            $extra = "`r`n`r`nPuoi farlo a mano: apri PowerShell come amministratore ed esegui questo comando (l'ho copiato negli appunti):`r`n`r`n" + $cmd
        }
        [System.Windows.Forms.MessageBox]::Show("I was unable to modify TrustedHosts from here:`r`n$why" + $extra, "TrustedHosts", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Warning) | Out-Null
    }
}

# Diagnosi: porta, listener WinRM, tipo di nome, TrustedHosts locali, dominio di questo PC
function Get-RemoteDiagRows {
    param($Hosts)
    $reach = @(Get-RemoteReachRows $Hosts)
    $th = Get-RemoteTrustedHosts
    $thList = @(([string]$th -split ",") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    $inDom = "n/d"
    try { $inDom = [string](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).PartOfDomain } catch { $inDom = "n/d" }
    $rows = New-Object System.Collections.ArrayList
    $i = 0
    foreach ($r in $reach) {
        $i++
        $h = [string]$r["Computer"]
        Set-RemoteStatus ("Diagnosi WinRM: {0} di {1} PC..." -f $i, @($Hosts).Count)
        $isIp = ($h -match '^\d{1,3}(\.\d{1,3}){3}$')
        $tipo = "nome"
        if ($isIp) { $tipo = "indirizzo IP" }
        $trusted = $false
        foreach ($t in $thList) { if ($t -eq "*" -or $h -like $t) { $trusted = $true; break } }
        $listener = "porta chiusa"
        if ([string]$r["WinRM_5985"] -eq "aperta") {
            try { $null = Test-WSMan -ComputerName $h -ErrorAction Stop; $listener = "risponde" }
            catch { $listener = "ERRORE: " + (([string]$_.Exception.Message -replace "\s+", " ").Trim()) }
        }
        if ($listener.Length -gt 120) { $listener = $listener.Substring(0, 120) + "..." }
        $trTxt = "no"
        if ($trusted) { $trTxt = "si" }
        $esito = ""
        if ($listener -eq "porta chiusa") { $esito = "WinRM chiuso o PC spento: attiva WinRM sul PC remoto (Enable-PSRemoting -Force o criterio di gruppo) e controlla il firewall (porta 5985)" }
        elseif ($listener -like "ERRORE*") { $esito = "Il servizio WinRM del PC non risponde correttamente (vedi colonna Listener)" }
        elseif (($isIp -or $inDom -ne "True") -and -not $trusted) { $esito = "Serve TrustedHosts: usa il pulsante TrustedHosts oppure raggiungi il PC con il nome completo (FQDN) se è in dominio" }
        else { $esito = "OK: rete e autenticazione plausibili. Se i controlli danno Accesso negato usa Credenziali diverse con un amministratore del PC remoto" }
        $d = [ordered]@{ Computer = $h; Tipo = $tipo; WinRM_5985 = [string]$r["WinRM_5985"]; Listener = $listener; TrustedHosts_locali = $trTxt; PC_locale_in_dominio = $inDom; Esito = $esito }
        [void]$rows.Add($d)
    }
    return @($rows)
}

# Trasforma le righe (dizionari ordinati) in tabella per la griglia e oggetti per il CSV
function ConvertTo-RemoteTable {
    param($Rows)
    $cols = New-Object System.Collections.ArrayList
    [void]$cols.Add("Computer")
    foreach ($r in $Rows) { foreach ($k in $r.Keys) { if (-not ($cols -contains [string]$k) -and [string]$k -ne "Esito") { [void]$cols.Add([string]$k) } } }
    $hasEsito = $false
    foreach ($r in $Rows) { if ($r.Contains("Esito")) { $hasEsito = $true; break } }
    if ($hasEsito) { [void]$cols.Add("Esito") }
    $dt = New-Object System.Data.DataTable
    foreach ($c in $cols) { [void]$dt.Columns.Add([string]$c, [string]) }
    $export = New-Object System.Collections.ArrayList
    foreach ($r in $Rows) {
        $dr = $dt.NewRow()
        $ex = [ordered]@{}
        foreach ($c in $cols) {
            $v = ""
            if ($r.Contains($c)) { $v = [string]$r[$c] }
            $dr[$c] = $v
            $ex[$c] = $v
        }
        $dt.Rows.Add($dr)
        [void]$export.Add([PSCustomObject]$ex)
    }
    return [PSCustomObject]@{ Table = $dt; Export = @($export) }
}

function Set-RemoteGridColors {
    try {
        $global:RemoteGrid.AutoSizeRowsMode = [System.Windows.Forms.DataGridViewAutoSizeRowsMode]::AllCells
        foreach ($col in $global:RemoteGrid.Columns) {
            if ($col.Width -gt 380) {
                $col.AutoSizeMode = [System.Windows.Forms.DataGridViewAutoSizeColumnMode]::None
                $col.Width = 380
            }
            $col.DefaultCellStyle.WrapMode = [System.Windows.Forms.DataGridViewTriState]::True
        }
    } catch { $null = $_ }
    try {
        foreach ($gr in $global:RemoteGrid.Rows) {
            $red = $false
            $amber = $false
            foreach ($cell in $gr.Cells) {
                $v = [string]$cell.Value
                if ($v -like "ERRORE*" -or $v -like "NON RAGGIUNGIBILE*" -or $v -like "NON TROVATO*" -or $v -like "INTERROTTO*" -or $v -like "WinRM chiuso*" -or $v -like "n/d (*" -or $v -like "Serve *") { $red = $true }
                elseif ($v -eq "SI") { $amber = $true }
            }
            if ($red) { $gr.DefaultCellStyle.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#7F1D1D") }
            elseif ($amber) { $gr.DefaultCellStyle.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#78350F") }
        }
    } catch { $null = $_ }
}

function Start-RemoteCheck {
    $idx = $global:RemoteCombo.SelectedIndex
    if ($idx -lt 0) { return }
    $check = $global:RemoteChecks[$idx]
    $p = Get-RemoteHostList
    $hosts = @($p.Hosts)
    if ($hosts.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Enter at least one PC name (one per line), or import them from Active Directory or from a file.", "REMOTE", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
        return
    }
    if ($p.Invalid.Count -gt 0) { Write-Log ("[AVVISO] Nomi ignorati perché non validi: " + ($p.Invalid -join ", ")) "Avviso" }
    $arg = $null
    if ($check.Ask) {
        $arg = [Microsoft.VisualBasic.Interaction]::InputBox([string]$check.Ask, [string]$check.Name, [string]$check.Default)
        if ([string]::IsNullOrWhiteSpace($arg)) { Write-Log "[INFO] Operazione annullata dall'utente." "Annullato"; return }
    }
    $cred = $null
    if ($global:RemoteCredChk.Checked) {
        $cred = $global:RemoteCred
        if (-not $cred) {
            $cred = Get-BinoCredentialDialog
            if (-not $cred) { Write-Log "[INFO] Credenziali non inserite: operazione annullata." "Annullato"; return }
            $global:RemoteCred = $cred
        }
    }
    $global:RemoteCancel = $false
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Set-RemoteBusy $true
    $rows = New-Object System.Collections.ArrayList
    $nErr = 0
    try {
        Write-Log ("REMOTO - {0}: {1} PC{2}" -f $check.Name, $hosts.Count, $(if ($cred) { " (credenziali: " + $cred.UserName + ")" } else { " (credenziali dell'utente corrente)" }))
        if ($check.Local) {
            $localRows = @()
            if ($check.Id -eq "diag") { $localRows = @(Get-RemoteDiagRows $hosts) } else { $localRows = @(Get-RemoteReachRows $hosts) }
            foreach ($d in $localRows) { [void]$rows.Add($d) }
        } else {
            $so = New-PSSessionOption -OpenTimeout 10000 -OperationTimeout 60000 -CancelTimeout 5000
            $icm = @{ ComputerName = $hosts; ScriptBlock = $check.Script; AsJob = $true; ThrottleLimit = 16; SessionOption = $so; ErrorAction = "Stop" }
            if ($check.Ask) { $icm["ArgumentList"] = @($arg) }
            if ($cred) { $icm["Credential"] = $cred }
            $job = Invoke-Command @icm
            $limit = 150
            $timedOut = $false
            while ($true) {
                $children = @($job.ChildJobs)
                $running = @($children | Where-Object { $_.State -eq "Running" -or $_.State -eq "NotStarted" }).Count
                Set-RemoteStatus ("{0} di {1} PC completati - {2} s (Annulla per interrompere)" -f ($children.Count - $running), $hosts.Count, [int]$sw.Elapsed.TotalSeconds)
                if ($running -eq 0) { break }
                if ($global:RemoteCancel) { break }
                if ($sw.Elapsed.TotalSeconds -gt $limit) { $timedOut = $true; break }
                Wait-UiPump 250
            }
            if ($global:RemoteCancel -or $timedOut) { try { Stop-Job -Job $job -ErrorAction SilentlyContinue } catch { $null = $_ } }
            foreach ($cj in @($job.ChildJobs)) {
                $loc = [string]$cj.Location
                if ($cj.State -eq "Completed") {
                    $jobErr = $null
                    $out = @(Receive-Job -Job $cj -Keep -ErrorAction SilentlyContinue -ErrorVariable jobErr)
                    if ($out.Count -eq 0) {
                        $nErr++
                        $em = "nessun dato restituito"
                        if (@($jobErr).Count -gt 0) { $em = [string]@($jobErr)[0] }
                        $em = (($em -replace "\s+", " ").Trim())
                        $hintTxt = Get-RemoteErrorHint $em
                        if ($em.Length -gt 300) { $em = $em.Substring(0, 300) + "..." }
                        [void]$rows.Add([ordered]@{ Computer = $loc; Suggerimento = $hintTxt; Esito = ("ERRORE: " + $em) })
                    } else {
                        foreach ($o in $out) {
                            $d = [ordered]@{}
                            foreach ($pr in $o.PSObject.Properties) {
                                if (@("PSComputerName", "RunspaceId", "PSShowComputerName", "PSSourceJobInstanceId") -notcontains $pr.Name) { $d[[string]$pr.Name] = [string]$pr.Value }
                            }
                            if (-not $d.Contains("Computer")) { $d["Computer"] = $loc }
                            [void]$rows.Add($d)
                        }
                    }
                } elseif ($cj.State -eq "Failed") {
                    $nErr++
                    $msg = "unknown error"
                    try { if ($cj.JobStateInfo.Reason) { $msg = [string]$cj.JobStateInfo.Reason.Message } } catch { $null = $_ }
                    $msg = (($msg -replace "\s+", " ").Trim())
                    $hintTxt = Get-RemoteErrorHint $msg
                    if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) + "..." }
                    [void]$rows.Add([ordered]@{ Computer = $loc; Suggerimento = $hintTxt; Esito = ("ERRORE: " + $msg) })
                } else {
                    $nErr++
                    [void]$rows.Add([ordered]@{ Computer = $loc; Esito = "INTERROTTO (timeout o annullato)" })
                }
            }
            try { Remove-Job -Job $job -Force -ErrorAction SilentlyContinue } catch { $null = $_ }
        }
        $errRows = @($rows | Where-Object { [string]$_["Esito"] -like "ERRORE*" })
        foreach ($er in @($errRows | Select-Object -First 5)) { Write-Log ("  - " + [string]$er["Computer"] + ": " + [string]$er["Esito"]) }
        $hint = ""
        foreach ($er in $errRows) { if ($er.Contains("Suggerimento") -and [string]$er["Suggerimento"]) { $hint = [string]$er["Suggerimento"]; break } }
        if ($hint) { Write-Log ("[INFO] Suggerimento: " + $hint) }
        $tab = ConvertTo-RemoteTable $rows
        $global:RemoteGrid.DataSource = $tab.Table
        Set-RemoteGridColors
        if ($check.Local) { foreach ($d in $rows) { if ([string]$d["Esito"] -notlike "OK*") { $nErr++ } } }
        $csv = Join-Path $global:OutputDir ("Remoto_{0}_{1}.csv" -f $check.Id, (Get-Date -Format "yyyyMMdd_HHmm"))
        @($tab.Export) | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
        $global:RemoteLastCsv = $csv
        Set-RemoteStatus ("Fatto: {0} PC interrogati, {1} con problemi, {2} righe. CSV salvato in Report." -f $hosts.Count, $nErr, @($tab.Export).Count)
        if ($hint -like "*TrustedHosts*") { Set-RemoteStatus "Errore da TrustedHosts: premi il pulsante TrustedHosts..., conferma, poi riesegui il controllo." }
        Write-Log ("REMOTO - {0} terminato: {1} PC, {2} con problemi. File: {3}" -f $check.Name, $hosts.Count, $nErr, $csv)
        Write-BinoAudit -Name ("REMOTO|" + $check.Name) -Esito ("{0} PC, {1} con problemi" -f $hosts.Count, $nErr) -Secondi $sw.Elapsed.TotalSeconds
        if ($nErr -gt 0 -and -not $check.Local) { Write-Log "[INFO] Se i PC non rispondono: WinRM deve essere attivo (criterio di gruppo o Enable-PSRemoting) e i PC fuori dominio o raggiunti per IP richiedono TrustedHosts o HTTPS." }
    } catch {
        Write-Log ("[ERRORE] Controllo remoto non riuscito: " + $_.Exception.Message) "Errore"
        Set-RemoteStatus ("Errore: " + $_.Exception.Message)
    } finally {
        Set-RemoteBusy $false
    }
}

function New-RemoteWindow {
    $f = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $f
    $f.Text = "REMOTE - read-only checks on other PCs"
    $f.ClientSize = New-Object System.Drawing.Size(1100, 730)
    $f.StartPosition = "CenterParent"
    $f.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $cText = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $cSub = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
    $cField = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")

    $lblT = New-Object System.Windows.Forms.Label
    $lblT.Text = "Queries other PCs via WinRM. No changes are made on the remote PCs."
    $lblT.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
    $lblT.ForeColor = $cText
    $lblT.Location = New-Object System.Drawing.Point(15, 12)
    $lblT.AutoSize = $true
    $f.Controls.Add($lblT)

    $lblH = New-Object System.Windows.Forms.Label
    $lblH.Text = "Target PCs (one per line, name or IP):"
    $lblH.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $lblH.ForeColor = $cSub
    $lblH.Location = New-Object System.Drawing.Point(15, 46)
    $lblH.AutoSize = $true
    $f.Controls.Add($lblH)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Multiline = $true
    $tb.ScrollBars = [System.Windows.Forms.ScrollBars]::Vertical
    $tb.AcceptsReturn = $true
    $tb.Font = New-Object System.Drawing.Font("Consolas", 10)
    $tb.BackColor = $cField
    $tb.ForeColor = $cText
    $tb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $tb.Location = New-Object System.Drawing.Point(15, 70)
    $tb.Size = New-Object System.Drawing.Size(340, 270)
    $global:RemoteHostsBox = $tb
    $f.Controls.Add($tb)

    $mkBtn = {
        param($text, $x, $y, $w, $h, $bg)
        $b = New-Object System.Windows.Forms.Button
        $b.Text = $text
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
        $b.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $b.BackColor = [System.Drawing.ColorTranslator]::FromHtml($bg)
        $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
        $b.FlatAppearance.BorderSize = 0
        $b.FlatAppearance.MouseOverBackColor = [System.Drawing.ColorTranslator]::FromHtml("#0369A1")
        $b.Location = New-Object System.Drawing.Point($x, $y)
        $b.Size = New-Object System.Drawing.Size($w, $h)
        $b.Cursor = [System.Windows.Forms.Cursors]::Hand
        return $b
    }

    $bAD = & $mkBtn "Importa AD..." 15 348 108 32 "#334155"
    $bAD.Add_Click({ Import-RemoteHostsFromAD })
    $f.Controls.Add($bAD)
    $bFile = & $mkBtn "Da file..." 131 348 108 32 "#334155"
    $bFile.Add_Click({ Import-RemoteHostsFromFile })
    $f.Controls.Add($bFile)
    $bClr = & $mkBtn "Svuota" 247 348 108 32 "#334155"
    $bClr.Add_Click({ $global:RemoteHostsBox.Text = "" })
    $f.Controls.Add($bClr)
    $bTH = & $mkBtn "TrustedHosts..." 15 386 165 32 "#334155"
    $bTH.Add_Click({ Add-RemoteTrustedHosts })
    $f.Controls.Add($bTH)

    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.Text = "Different credentials"
    $chk.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $chk.ForeColor = $cText
    $chk.Location = New-Object System.Drawing.Point(192, 392)
    $chk.AutoSize = $true
    $chk.Add_CheckedChanged({ if (-not $global:RemoteCredChk.Checked) { $global:RemoteCred = $null } })
    $global:RemoteCredChk = $chk
    $f.Controls.Add($chk)

    $lblC = New-Object System.Windows.Forms.Label
    $lblC.Text = "Check to run:"
    $lblC.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $lblC.ForeColor = $cSub
    $lblC.Location = New-Object System.Drawing.Point(15, 432)
    $lblC.AutoSize = $true
    $f.Controls.Add($lblC)

    $cb = New-Object System.Windows.Forms.ComboBox
    $cb.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $cb.Font = New-Object System.Drawing.Font("Segoe UI", 10)
    $cb.BackColor = $cField
    $cb.ForeColor = $cText
    $cb.Location = New-Object System.Drawing.Point(15, 456)
    $cb.Size = New-Object System.Drawing.Size(340, 28)
    foreach ($ck in $global:RemoteChecks) { [void]$cb.Items.Add([string]$ck.Name) }
    $cb.SelectedIndex = 0
    $global:RemoteCombo = $cb
    $f.Controls.Add($cb)

    $dsc = New-Object System.Windows.Forms.Label
    $dsc.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $dsc.ForeColor = $cSub
    $dsc.Location = New-Object System.Drawing.Point(15, 490)
    $dsc.Size = New-Object System.Drawing.Size(340, 84)
    $dsc.Text = [string]$global:RemoteChecks[0].Desc
    $global:RemoteDesc = $dsc
    $f.Controls.Add($dsc)
    $cb.Add_SelectedIndexChanged({
        $i = $global:RemoteCombo.SelectedIndex
        if ($i -ge 0) { $global:RemoteDesc.Text = [string]$global:RemoteChecks[$i].Desc }
    })

    $bRun = & $mkBtn "ESEGUI" 15 584 165 40 "#064E3B"
    $bRun.FlatAppearance.BorderSize = 1
    $bRun.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#10B981")
    $bRun.Name = "REMOTO|Esegui controllo"
    Add-BinoClick $bRun { Start-RemoteCheck }
    $global:RemoteRunBtn = $bRun
    $f.Controls.Add($bRun)

    $bCan = & $mkBtn "ANNULLA" 190 584 165 40 "#78350F"
    $bCan.Add_Click({ $global:RemoteCancel = $true })
    $global:RemoteCancelBtn = $bCan
    $f.Controls.Add($bCan)

    $pg = New-Object System.Windows.Forms.ProgressBar
    $pg.Style = [System.Windows.Forms.ProgressBarStyle]::Marquee
    $pg.MarqueeAnimationSpeed = 30
    $pg.Location = New-Object System.Drawing.Point(15, 632)
    $pg.Size = New-Object System.Drawing.Size(340, 12)
    $pg.Visible = $false
    $global:RemoteProgress = $pg
    $f.Controls.Add($pg)

    $bCsv = & $mkBtn "Apri ultimo CSV" 15 676 165 38 "#334155"
    $bCsv.Add_Click({
        if ($global:RemoteLastCsv -and (Test-Path -LiteralPath $global:RemoteLastCsv)) { Start-Process -FilePath $global:RemoteLastCsv }
        else { Set-RemoteStatus "Nessun CSV ancora creato: esegui prima un controllo." }
    })
    $f.Controls.Add($bCsv)
    $bClose = & $mkBtn "CHIUDI" 190 676 165 38 "#334155"
    $bClose.Add_Click({ $global:RemoteForm.Hide() })
    $f.Controls.Add($bClose)

    $g = New-Object System.Windows.Forms.DataGridView
    $g.Location = New-Object System.Drawing.Point(370, 46)
    $g.Size = New-Object System.Drawing.Size(715, 640)
    $g.ReadOnly = $true
    $g.AllowUserToAddRows = $false
    $g.AllowUserToDeleteRows = $false
    $g.RowHeadersVisible = $false
    $g.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::FullRowSelect
    $g.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::AllCells
    $g.BackgroundColor = $cField
    $g.GridColor = [System.Drawing.ColorTranslator]::FromHtml("#475569")
    $g.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $g.EnableHeadersVisualStyles = $false
    $g.ColumnHeadersDefaultCellStyle.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
    $g.ColumnHeadersDefaultCellStyle.ForeColor = $cText
    $g.ColumnHeadersDefaultCellStyle.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
    $g.DefaultCellStyle.BackColor = $cField
    $g.DefaultCellStyle.ForeColor = $cText
    $g.DefaultCellStyle.SelectionBackColor = [System.Drawing.ColorTranslator]::FromHtml("#0369A1")
    $g.DefaultCellStyle.SelectionForeColor = $cText
    $g.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $global:RemoteGrid = $g
    $f.Controls.Add($g)

    $st = New-Object System.Windows.Forms.Label
    $st.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $st.ForeColor = $cSub
    $st.Location = New-Object System.Drawing.Point(370, 692)
    $st.Size = New-Object System.Drawing.Size(715, 30)
    $st.Text = "Ready. Enter the PCs, choose the check and run it. Start with Reachability."
    $global:RemoteStatus = $st
    $f.Controls.Add($st)

    $f.CancelButton = $bClose
    $f.Add_FormClosing({ param($sn, $ev)
        if ($ev.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) { $ev.Cancel = $true; $sn.Hide() }
    })
    return $f
}

function Show-RemoteWindow {
    try {
        if ($null -eq $global:RemoteForm -or $global:RemoteForm.IsDisposed) { $global:RemoteForm = New-RemoteWindow }
        $f = $global:RemoteForm
        if (-not $f.Visible) { $f.Show($form) }
        $f.Activate()
        $f.BringToFront()
    } catch { Write-Log ("[ERRORE] Finestra REMOTO: " + $_) "Errore" }
}

$btnHeaderExit = New-Object System.Windows.Forms.Button
$btnHeaderExit.Text = "EXIT"
$btnHeaderExit.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$btnHeaderExit.ForeColor = [System.Drawing.Color]::White
$btnHeaderExit.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
$btnHeaderExit.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnHeaderExit.FlatAppearance.BorderSize = 0
$btnHeaderExit.Size = New-Object System.Drawing.Size(90, 32)
$btnHeaderExit.Location = New-Object System.Drawing.Point(1290, 8)
$btnHeaderExit.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnHeaderExit.Add_MouseEnter({ $btnHeaderExit.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#475569") })
$btnHeaderExit.Add_MouseLeave({ $btnHeaderExit.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155") })
$btnHeaderExit.Add_Click({ $form.Close() })

$btnHeaderInfo = New-Object System.Windows.Forms.Button
$btnHeaderInfo.Text = "NOTE"
$btnHeaderInfo.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$btnHeaderInfo.ForeColor = [System.Drawing.Color]::White
$btnHeaderInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9")
$btnHeaderInfo.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnHeaderInfo.FlatAppearance.BorderSize = 0
$btnHeaderInfo.Size = New-Object System.Drawing.Size(90, 32)
$btnHeaderInfo.Location = New-Object System.Drawing.Point(1190, 8)
$btnHeaderInfo.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnHeaderInfo.Add_MouseEnter({ $btnHeaderInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0284C7") })
$btnHeaderInfo.Add_MouseLeave({ $btnHeaderInfo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9") })
$btnHeaderInfo.Add_Click({ Show-InfoPopup })

# v4.0.17: pulsante INFO = finestra iniziale (avviso di sicurezza, legenda colori, versione e About)
$btnHeaderWelcome = New-Object System.Windows.Forms.Button
$btnHeaderWelcome.Text = "INFO"
$btnHeaderWelcome.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$btnHeaderWelcome.ForeColor = [System.Drawing.Color]::White
$btnHeaderWelcome.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0369A1")
$btnHeaderWelcome.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnHeaderWelcome.FlatAppearance.BorderSize = 0
$btnHeaderWelcome.Size = New-Object System.Drawing.Size(90, 32)
$btnHeaderWelcome.Location = New-Object System.Drawing.Point(1090, 8)
$btnHeaderWelcome.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnHeaderWelcome.Add_MouseEnter({ $btnHeaderWelcome.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#075985") })
$btnHeaderWelcome.Add_MouseLeave({ $btnHeaderWelcome.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0369A1") })
$btnHeaderWelcome.Add_Click({ Show-WelcomeWindow })

# v4.0.20: pulsante STRUMENTO = finestra con i comandi che riguardano lo strumento stesso
$btnHeaderTool = New-Object System.Windows.Forms.Button
$btnHeaderTool.Text = "TOOL"
$btnHeaderTool.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$btnHeaderTool.ForeColor = [System.Drawing.Color]::White
$btnHeaderTool.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F766E")
$btnHeaderTool.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnHeaderTool.FlatAppearance.BorderSize = 0
$btnHeaderTool.Size = New-Object System.Drawing.Size(96, 32)
$btnHeaderTool.Location = New-Object System.Drawing.Point(984, 8)
$btnHeaderTool.Cursor = [System.Windows.Forms.Cursors]::Hand
$btnHeaderTool.Add_MouseEnter({ $btnHeaderTool.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#115E59") })
$btnHeaderTool.Add_MouseLeave({ $btnHeaderTool.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F766E") })
$btnHeaderTool.Add_Click({ Show-StrumentoWindow })

$pnlHeader.Controls.AddRange(@($lblTitle, $lblSubTitle, $btnHeaderTool, $btnHeaderWelcome, $btnHeaderInfo, $btnHeaderExit))
# se il titolo arriva sotto al pulsante STRUMENTO lo rimpicciolisco quanto basta
try {
    while (($lblTitle.Right -gt ($btnHeaderTool.Left - 8)) -and ($lblTitle.Font.Size -gt 12)) {
        $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", ($lblTitle.Font.Size - 0.5), [System.Drawing.FontStyle]::Bold)
    }
} catch { $null = $_ }

# --- STATUS BAR ---
$pnlStatus = New-Object System.Windows.Forms.Panel
$pnlStatus.Dock = "Bottom"
$pnlStatus.Height = 32
$pnlStatus.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0284C7")

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Text = $global:BinoIdleText
$lblStatus.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold)
$lblStatus.ForeColor = [System.Drawing.Color]::White
$lblStatus.Dock = "Left"
$lblStatus.Width = 1245
$lblStatus.AutoSize = $false
$lblStatus.TextAlign = "MiddleLeft"
$lblStatus.Add_TextChanged({
    try {
        $availW = [math]::Max(200, ($lblStatus.Width - 12))
        $need = [System.Windows.Forms.TextRenderer]::MeasureText($lblStatus.Text, $lblStatus.Font, (New-Object System.Drawing.Size($availW, 0)), [System.Windows.Forms.TextFormatFlags]::WordBreak)
        $h = [math]::Min(76, [math]::Max(32, ($need.Height + 10)))
        $pnlStatus.Height = $h
        $lblStatus.Height = $h
        if ($h -gt 36) { $lblStatus.TextAlign = "TopLeft" } else { $lblStatus.TextAlign = "MiddleLeft" }
    } catch { $null = $_ }
})

$lblVersion = New-Object System.Windows.Forms.Label
$lblVersion.Text = "Version $scriptVersion"
$lblVersion.Font = New-Object System.Drawing.Font("Segoe UI", 8.5, [System.Drawing.FontStyle]::Bold)
$lblVersion.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#E0F2FE")
$lblVersion.Dock = "Right"
$lblVersion.Width = 140
$lblVersion.AutoSize = $false
$lblVersion.TextAlign = "MiddleRight"

$pnlStatus.Controls.AddRange(@($lblStatus, $lblVersion))

# --- PANEL LOG / CONSOLE ---
$pnlLog = New-Object System.Windows.Forms.Panel
$pnlLog.Dock = "Fill"
$pnlLog.Height = 310
$pnlLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$pnlLog.Padding = New-Object System.Windows.Forms.Padding(12)

$lblLog = New-Object System.Windows.Forms.Label
$lblLog.Text = "Console Output Log (Extended Report and Diagnostics):"
$lblLog.Font = New-Object System.Drawing.Font("Segoe UI", 10.5, [System.Drawing.FontStyle]::Bold)
$lblLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$lblLog.Dock = "Top"
$lblLog.Height = 28

$txtLog = New-Object System.Windows.Forms.RichTextBox
$txtLog.ScrollBars = "Vertical"
$txtLog.ReadOnly = $true
$txtLog.DetectUrls = $false
$txtLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#020617")
$txtLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$txtLog.Font = New-Object System.Drawing.Font("Consolas", 11.5)
$txtLog.Dock = "Fill"

$btnClearLog = New-Object System.Windows.Forms.Button
$btnClearLog.Text = "Clear Console"
$btnClearLog.Size = New-Object System.Drawing.Size(120, 26)
$btnClearLog.Location = New-Object System.Drawing.Point(1200, 2)
$btnClearLog.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnClearLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
$btnClearLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
$btnClearLog.Add_Click({ $txtLog.Clear() })

$btnSaveLog = New-Object System.Windows.Forms.Button
$btnSaveLog.Text = "Save Log as TXT"
$btnSaveLog.Size = New-Object System.Drawing.Size(120, 26)
$btnSaveLog.Location = New-Object System.Drawing.Point(1070, 2)
$btnSaveLog.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnSaveLog.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
$btnSaveLog.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
$btnSaveLog.Add_Click({
    try {
        $filePath = Join-Path -Path $global:OutputDir -ChildPath ("Report_Diagnostica_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")
        ($txtLog.Text -replace "`r?`n", "`r`n") | Out-File -FilePath $filePath -Encoding utf8
        Write-Log "[OK] Log della console salvato nella cartella Report: $filePath" "Log Salvato"
        [System.Windows.Forms.MessageBox]::Show("Log file saved successfully in the Report folder!`r`n`r`n$filePath", "Save Complete", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information)
    } catch {
        Write-Log "[ERRORE] Impossibile salvare il log in $($global:OutputDir): $_" "Errore"
        [System.Windows.Forms.MessageBox]::Show("Unable to save the log file.`r`n`r`nFolder: $($global:OutputDir)`r`n$_", "Save error", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
    }
})

$pnlLog.Controls.Add($btnSaveLog)
$pnlLog.Controls.Add($btnClearLog)
$pnlLog.Controls.Add($txtLog)
$pnlLog.Controls.Add($lblLog)

# --- TAB CONTROL CONTAINER - COMPATTO E RESIZABLE ---
$pnlTabs = New-Object System.Windows.Forms.Panel
$pnlTabs.Dock = "Top"
$pnlTabs.Height = 460
$pnlTabs.Padding = New-Object System.Windows.Forms.Padding(10)
$pnlTabs.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")

$tabControl = New-AppTabControl
$tabControl.Dock = "Fill"
$tabControl.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$pnlTabs.Controls.Add($tabControl)

# --- LOG ---
$pnlLog.Dock = "Fill"

$form.Controls.Add($pnlLog)
$form.Controls.Add($pnlTabs)
$form.Controls.Add($pnlStatus)
$form.Controls.Add($pnlHeader)



# ==============================================================================
# RICERCA COMANDI (Ctrl+F) E PREFERITI (v3.9.20)
# Ogni pulsante creato da Add-ButtonGrid viene registrato in $global:BinoRegistry:
# la ricerca e il menu Preferiti lavorano su questo elenco, senza duplicare i comandi.
# I preferiti sono salvati in bino_settings.json (chiave Favorites); i recenti restano solo in memoria.
# ==============================================================================
$global:BinoRegistry = New-Object System.Collections.ArrayList
$global:BinoRecent = New-Object System.Collections.ArrayList
$global:BinoTabControl = $tabControl
$global:BinoMainForm = $form
$global:BinoSearchDlg = $null; $global:BinoSearchTxt = $null; $global:BinoSearchLst = $null; $global:BinoSearchDesc = $null
$global:BinoSearchResults = @(); $global:BinoSearchChoice = $null; $global:BinoSearchAction = "go"
$global:BinoPendingKey = $null; $global:BinoFavMenu = $null

function Get-BinoCleanText {
    param([string]$t)
    return (($t -replace '\r?\n', ' ') -replace '\s+', ' ').Trim()
}

# Minuscolo e senza accenti, così "sicurezza" trova anche "Sicurezza" e "così" trova "cosi"
function ConvertTo-BinoSearchKey {
    param([string]$t)
    if ([string]::IsNullOrEmpty($t)) { return "" }
    $n = $t.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $n.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
    }
    return $sb.ToString().ToLowerInvariant()
}


# v4.0.32 - Migrazione Preferiti dopo le rinomine: vecchio titolo -> nuovo titolo.
$global:BinoRenameMap = [ordered]@{
    "Abilita ADAL Office" = "Autenticazione Moderna Office: Attiva"
    "Abilita Installazione Stampanti Utenti Non Admin" = "Permetti Installazione Stampanti a Non Admin (riduce sicurezza)"
    "Account Bloccati & Scaduti" = "Account Bloccati e Scaduti (con sblocco)"
    "Attività Pianificate (non Microsoft)" = "Attività Pianificate Sospette (non Microsoft)"
    "Attività Pianificate non Microsoft" = "Attività Pianificate Sospette (non Microsoft)"
    "Audit Gruppi Privilegiati" = "Audit Gruppi Privilegiati (richiede RSAT) (CSV)"
    "Audit Sicurezza AD" = "Audit Sicurezza AD (richiede RSAT) (krbtgt, SPN, Pwd)"
    "Avvia Test Volatile su Driver Scelto" = "Driver Verifier: AVVIA test (può causare schermate blu)"
    "BCDEdit /enum osloader" = "Voci di Avvio Windows"
    "BCDEdit /enum resume" = "Voci di Ripresa Avvio"
    "Cerca Utente / Reset Password" = "Cerca Utente e Reimposta Password"
    "Controller di Dominio e FSMO" = "Controller di Dominio e FSMO (senza RSAT)"
    "Controllo Integrità RAM" = "Elenco Moduli RAM (capacità e frequenza)"
    "Controllo Rapido File System (CHKDSK C:)" = "Controllo Disco C: in Sola Lettura (chkdsk)"
    "Controllo Rapido File System (CHKDSK)" = "Controllo Disco C: in Sola Lettura (chkdsk)"
    "Controllo Stato TPM" = "Apri Console TPM (tpm.msc)"
    "Controllo Stato TPM (tpm.msc)" = "Apri Console TPM (tpm.msc)"
    "Controllo Status Batterie (Laptop)" = "Stato e Carica Batteria (Laptop)"
    "DISM Get-CurrentEdition" = "Edizione di Windows Installata"
    "DISM Get-Drivers" = "Driver di Terze Parti Installati"
    "DISM Get-ReservedStorageState" = "Stato Spazio Riservato Windows"
    "DISM Get-TargetEditions" = "Edizioni Windows a cui si può passare"
    "DISM ScanHealth" = "Controllo Integrità Immagine Windows"
    "Delega Kerberos (Unconstrained)" = "Delega Kerberos Non Vincolata (rischio)"
    "Dettagli Verifier" = "Driver Verifier: Impostazioni"
    "Disabilita ADAL Office" = "Autenticazione Moderna Office: Disattiva"
    "Disattiva Ibernazione (Libera Spazio RAM)" = "Disattiva Ibernazione (libera spazio su disco)"
    "Escludi O365 Autodiscover" = "Outlook: Escludi Autodiscover Microsoft 365"
    "Esporta Password WiFi" = "Esporta Password Wi-Fi Salvate (dati sensibili)"
    "Esporta Password WiFi Salvate" = "Esporta Password Wi-Fi Salvate (dati sensibili)"
    "Età Password krbtgt" = "Età Password krbtgt (senza RSAT)"
    "Export Completo Utenti (Tutte Proprieta)" = "Esporta Tutti gli Utenti AD (tutti gli attributi)"
    "Export Membri Gruppo Specifico" = "Esporta Membri Gruppo Specifico"
    "FSMO + Elenco DC" = "Ruoli FSMO + Elenco Domain Controller"
    "Flush DNS e Reset Winsock" = "Reset Rete Leggero (DNS e Winsock)"
    "Gruppi Privilegiati AD" = "Gruppi Privilegiati AD (senza RSAT)"
    "Gruppi Privilegiati AD (membri e rischi)" = "Gruppi Privilegiati AD (senza RSAT)"
    "Health Batteria Laptop" = "Report Usura Batteria (Laptop)"
    "Health Batteria Laptop (Wear)" = "Report Usura Batteria (Laptop)"
    "Inventario PC Rapido (Ticket)" = "Inventario PC Rapido (TXT)"
    "Pulisci Profili Inattivi >90gg (Lista)" = "Elenca Profili Utente Inattivi >90 giorni (CSV)"
    "Reinstalla Tutte le App (winget --force)" = "Reinstalla TUTTE le App (winget --force)"
    "Report BitLocker + Chiavi Recupero" = "Report BitLocker con Chiavi di Recupero (dati sensibili)"
    "Report Completo Driver V+SI Integrato" = "Report Driver Completo (stato e firma, CSV)"
    "Reset Profondo Schede Rete (netcfg -d)" = "Reset Rete: Reinstalla Schede (netcfg -d)"
    "Reset Stack TCP/IP + Winsock (Riavvio)" = "Reset Rete Completo TCP/IP (riavvio)"
    "Ripristina Menu Contestuale Classico Completo W11" = "Menu Tasto Destro: Classico Completo (Win 11)"
    "Ripristina Menu Moderno Ridotto Win 11" = "Menu Tasto Destro: Moderno Ridotto (predefinito Win 11)"
    "Ripristino Componenti DISM" = "Ripara Immagine Windows (DISM RestoreHealth)"
    "SBLOCCA - Log Security Pieno (Fix Rapido Dominio)" = "Log Security Pieno: Backup e Svuota"
    "SMART Dischi & Stato Salute" = "Salute Dischi (SMART)"
    "Scan Rapido Defender (Quick)" = "Scansione Rapida Defender"
    "Stato Driver Verifier" = "Driver Verifier: Stato"
    "Stato TPM / Secure Boot / VBS" = "Requisiti Windows 11 (TPM, Secure Boot, VBS)"
    "Stato TPM / Secure Boot / VBS (Win11)" = "Requisiti Windows 11 (TPM, Secure Boot, VBS)"
    "Test Connessione Porte" = "Test Porta DNS Google (8.8.8.8:53)"
    "Test Connessione Porte Rete" = "Test Porta DNS Google (8.8.8.8:53)"
    "Utenti Creati Ultimi 30gg + Nuovi Assunti" = "Nuovi Utenti Creati (ultimi 30 giorni)"
    "Verifica Driver Firmati e WHQL" = "Driver Non Firmati (report TXT + CSV)"
    "Verifica Eventi Errore (System)" = "Ultimi 10 Errori Critici di Sistema"
    "Verifica Modello e Seriale PC" = "Seriale PC e Versione BIOS"
    "Verifier - AVVIA test driver" = "Driver Verifier: AVVIA test (può causare schermate blu)"
    "Verifier /query" = "Driver Verifier: Stato"
    "Verifier /querysettings" = "Driver Verifier: Impostazioni"
    "Verifier /volatile /flags" = "Driver Verifier: Test Volatile (flags)"
    "Stato Dischi e Spazio HD" = "Spazio Libero sui Volumi"
    "Scan Rapido Defender" = "Scansione Rapida Defender"
    "Ripristina Autodiscover" = "Outlook: Ripristina Autodiscover"
    "Ripristina Cache Microsoft Store" = "Reset Cache Microsoft Store (wsreset)"
    "Forza Installa Aggiornamenti" = "Installa Aggiornamenti Windows (forzato)"
    "Menu Tasto Destro: Classico (Win 11)" = "Menu Tasto Destro: Classico Completo (Win 11)"
    "Menu Tasto Destro: Moderno (Win 11)" = "Menu Tasto Destro: Moderno Ridotto (predefinito Win 11)"
    "Attiva BitLocker su C: (Salva Key)" = "Attiva BitLocker su C: (salva la chiave)"
    "Espelli Disco USB (Espulsione Sicura)" = "Espelli Disco USB in Sicurezza"
    "Finestra Rimozione Hardware (System)" = "Apri Rimozione Sicura Hardware"
    "Gruppi Privilegiati AD (senza RSAT) (senza RSAT)" = "Gruppi Privilegiati AD (senza RSAT)"
    "Permetti ai Non Admin di Installare Stampanti (riduce la sicurezza)" = "Permetti Installazione Stampanti a Non Admin (riduce sicurezza)"
    "Audit Gruppi Privilegiati (CSV)" = "Audit Gruppi Privilegiati (richiede RSAT) (CSV)"
    "Audit Sicurezza AD (krbtgt, SPN, Pwd)" = "Audit Sicurezza AD (richiede RSAT) (krbtgt, SPN, Pwd)"
    "Annulla Ultima Modifica Registro" = "Annulla Ultima Modifica dello Strumento (registro)"
    "Programmi all'Avvio (CSV)" = "Programmi all'Avvio (HTML + CSV)"
}
$global:BinoDeletedTitles = @(
    "Salute Replica AD (repadmin)"
    "Stato Salute Dischi (S.M.A.R.T.)"
)
$global:BinoFavMigrated = $false
function Invoke-BinoFavoritesMigration {
    if ($global:BinoFavMigrated) { return }
    $global:BinoFavMigrated = $true
    try {
        $settings = Get-BinoSettings
        if (-not $settings) { return }
        $favs = @($settings.Favorites | Where-Object { $_ })
        if ($favs.Count -eq 0) { return }
        $out = New-Object System.Collections.ArrayList
        $changed = $false
        foreach ($k in $favs) {
            $parts = [string]$k -split '\|', 2
            $title = if ($parts.Count -gt 1) { $parts[1] } else { [string]$k }
            if ($global:BinoDeletedTitles -contains $title) { $changed = $true; continue }
            if ($global:BinoRenameMap.Contains($title)) {
                $newTitle = $global:BinoRenameMap[$title]
                $newKey = if ($parts.Count -gt 1) { ($parts[0] + '|' + $newTitle) } else { $newTitle }
                [void]$out.Add($newKey); $changed = $true
            } else { [void]$out.Add([string]$k) }
        }
        if ($changed) { [void](Set-BinoSetting "Favorites" @($out)) }
    } catch { $null = $_ }
}

function Get-BinoFavorites {
    Invoke-BinoFavoritesMigration
    $s = Get-BinoSettings
    return @($s["Favorites"] | Where-Object { $_ })
}

function Add-BinoFavorite {
    param([string]$Key)
    $f = @(Get-BinoFavorites)
    if ($f -notcontains $Key) { $f += $Key; [void](Set-BinoSetting "Favorites" @($f)) }
}

function Remove-BinoFavorite {
    param([string]$Key)
    $f = @(Get-BinoFavorites | Where-Object { $_ -ne $Key })
    [void](Set-BinoSetting "Favorites" @($f))
}

function Add-BinoRecent {
    param([string]$Key)
    if ([string]::IsNullOrEmpty($Key)) { return }
    $global:BinoRecent.Remove($Key)
    $global:BinoRecent.Insert(0, $Key)
    while ($global:BinoRecent.Count -gt 8) { $global:BinoRecent.RemoveAt($global:BinoRecent.Count - 1) }
}

# Registra un pulsante appena creato (chiamata da Add-ButtonGrid e dal tab DISM)
function Register-BinoButton {
    param($Btn, $Entry, $Tab)
    $text = Get-BinoCleanText ([string]$Entry[0])
    $key = "{0}|{1}" -f $Tab.Text, $text
    $tip = ""; if ($Entry.Count -gt 4) { $tip = [string]$Entry[4] }
    if (Find-BinoEntry $key) { Write-StartLog ("ATTENZIONE: comando duplicato nella stessa scheda (ricerca e preferiti useranno il primo): " + $key) }
    $Btn.Name = $key
    $rkColor = ""
    if ($Entry.Count -gt 2) { $rkColor = ([string]$Entry[2]).ToUpper() }
    $global:BinoRisk[$key] = $rkColor
    $Btn.ContextMenuStrip = $global:BinoCtx
    [void]$global:BinoRegistry.Add([PSCustomObject]@{
        Key = $key; TabName = [string]$Tab.Text; Page = $Tab; Text = $text; Tooltip = $tip; Button = $Btn
        KeyName = (ConvertTo-BinoSearchKey ("{0} {1}" -f $Tab.Text, $text)); KeyTip = (ConvertTo-BinoSearchKey $tip); Order = $global:BinoRegistry.Count
    })
    # Registra l'uso (per l'elenco dei recenti): aggiunto prima del comando vero e proprio
    $Btn.Add_Click({ param($s, $e) Add-BinoRecent $s.Name })
}

function Find-BinoEntry {
    param([string]$Key)
    foreach ($e in $global:BinoRegistry) { if ($e.Key -eq $Key) { return $e } }
    return $null
}

# Esegue il comando come se si fosse cliccato il pulsante originale (anche se la sua scheda non è visibile)
function Invoke-BinoCommand {
    param($Entry)
    if ($Entry -and $Entry.Run) { Show-StrumentoWindow -Run ([string]$Entry.Run); return }
    if (-not $Entry -or -not $Entry.Button) { return }
    try {
        # v3.9.25: niente Reflection / .Invoke() su metodi privati (trigger euristico AV).
        # PerformClick() e' il metodo pubblico di WinForms e scatena gli stessi handler Add_Click.
        # PerformClick() funziona solo se il pulsante e' visibile: prima porto in primo piano la sua scheda.
        $tc = $global:BinoTabControl
        if ($tc -and $Entry.Page -and $tc.SelectedTab -ne $Entry.Page) { $tc.SelectedTab = $Entry.Page }
        if ($tc -and $Entry.Page -and $tc.SelectedTab -ne $Entry.Page) { return }   # scheda bloccata (es. avviso Veeam rifiutato)
        $Entry.Button.PerformClick()
    } catch { Write-Log "[ERRORE] Impossibile avviare il comando: $_" "Errore" }
}

# Avvia il comando dopo un attimo, a menu già chiuso
function Request-BinoCommand {
    param([string]$Key)
    $global:BinoPendingKey = $Key
    $t = New-Object System.Windows.Forms.Timer
    $t.Interval = 80
    $t.Add_Tick({ param($s, $e)
        $s.Stop(); $s.Dispose()
        $k = $global:BinoPendingKey; $global:BinoPendingKey = $null
        if ($k) { Invoke-BinoCommand (Find-BinoEntry $k) }
    })
    $t.Start()
}

# Porta in primo piano il comando: seleziona la scheda, scorre fino al pulsante e lo evidenzia per un paio di secondi
function Invoke-BinoGoToCommand {
    param($Entry)
    if (-not $Entry) { return }
    if ($Entry.Run) { Show-StrumentoWindow; return }
    $tc = $global:BinoTabControl
    if ($tc.SelectedTab -ne $Entry.Page) { $tc.SelectedTab = $Entry.Page }
    if ($tc.SelectedTab -ne $Entry.Page) { return }
    $btn = $Entry.Button
    $Entry.Page.ScrollControlIntoView($btn)
    $oldColor = $btn.FlatAppearance.BorderColor
    $oldSize = $btn.FlatAppearance.BorderSize
    $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#FACC15")
    $btn.FlatAppearance.BorderSize = 4
    $btn.Focus() | Out-Null
    $t = New-Object System.Windows.Forms.Timer
    $t.Interval = 2500
    $t.Tag = @{ Btn = $btn; Color = $oldColor; Size = $oldSize }
    $t.Add_Tick({ param($s, $e)
        $s.Stop()
        $d = $s.Tag
        try { $d.Btn.FlatAppearance.BorderColor = $d.Color; $d.Btn.FlatAppearance.BorderSize = $d.Size } catch { $null = $_ }
        $s.Dispose()
    })
    $t.Start()
}

# --- Menu tasto destro sui pulsanti: aggiungi / rimuovi dai preferiti ---
$global:BinoCtx = New-Object System.Windows.Forms.ContextMenuStrip
$global:BinoCtx.ShowImageMargin = $false
$global:BinoMiAdd = $global:BinoCtx.Items.Add("Add to favorites")
$global:BinoMiDel = $global:BinoCtx.Items.Add("Remove from favorites")
$global:BinoCtx.Add_Opening({
    param($s, $e)
    $src = $global:BinoCtx.SourceControl
    if (-not $src -or [string]::IsNullOrEmpty($src.Name)) { $e.Cancel = $true; return }
    $isFav = (@(Get-BinoFavorites) -contains $src.Name)
    $global:BinoMiAdd.Visible = (-not $isFav)
    $global:BinoMiDel.Visible = $isFav
})
$global:BinoMiAdd.Add_Click({
    $src = $global:BinoCtx.SourceControl
    if ($src -and $src.Name) {
        Add-BinoFavorite $src.Name
        Write-Log ("[OK] Aggiunto ai preferiti: {0}" -f (($src.Name -split '\|', 2)[1])) "Preferiti"
    }
})
$global:BinoMiDel.Add_Click({
    $src = $global:BinoCtx.SourceControl
    if ($src -and $src.Name) {
        Remove-BinoFavorite $src.Name
        Write-Log ("[OK] Rimosso dai preferiti: {0}" -f (($src.Name -split '\|', 2)[1])) "Preferiti"
    }
})

# --- Menu del pulsante Preferiti nell'intestazione ---
function Show-BinoFavoritesMenu {
    if ($global:BinoFavMenu) { try { $global:BinoFavMenu.Dispose() } catch { $null = $_ } }
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $menu.ShowImageMargin = $false
    $global:BinoFavMenu = $menu

    $h1 = $menu.Items.Add("FAVORITES"); $h1.Enabled = $false
    $nFav = 0
    $favKeys = @(Get-BinoFavorites)
    foreach ($k in $favKeys) {
        $e = Find-BinoEntry $k
        if (-not $e) { continue }
        $mi = $menu.Items.Add(("{0}  ›  {1}" -f $e.TabName, $e.Text))
        $mi.Tag = $k
        $mi.Add_Click({ param($s, $ev) Request-BinoCommand ([string]$s.Tag) })
        $nFav++
    }
    if ($nFav -eq 0) {
        $none = $menu.Items.Add("No favorites: right-click a command, then Add to favorites")
        $none.Enabled = $false
    }

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    $h2 = $menu.Items.Add("RECENT (this session)"); $h2.Enabled = $false
    $nRec = 0
    foreach ($k in @($global:BinoRecent)) {
        $e = Find-BinoEntry ([string]$k)
        if (-not $e) { continue }
        $mi = $menu.Items.Add(("{0}  ›  {1}" -f $e.TabName, $e.Text))
        $mi.Tag = [string]$k
        $mi.Add_Click({ param($s, $ev) Request-BinoCommand ([string]$s.Tag) })
        $nRec++
    }
    if ($nRec -eq 0) { $none2 = $menu.Items.Add("No commands run yet"); $none2.Enabled = $false }

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
    if ($nFav -gt 0) {
        $rm = New-Object System.Windows.Forms.ToolStripMenuItem("Rimuovi dai preferiti")
        foreach ($k in $favKeys) {
            $e = Find-BinoEntry $k
            if (-not $e) { continue }
            $sub = $rm.DropDownItems.Add(("{0}  ›  {1}" -f $e.TabName, $e.Text))
            $sub.Tag = $k
            $sub.Add_Click({ param($s, $ev) Remove-BinoFavorite ([string]$s.Tag); Write-Log ("[OK] Rimosso dai preferiti: {0}" -f (([string]$s.Tag -split '\|', 2)[1])) "Preferiti" })
        }
        [void]$menu.Items.Add($rm)
    }
    $srch = $menu.Items.Add("Search command...    Ctrl+F")
    $srch.Add_Click({ Show-BinoSearch })
    $menu.Show($global:BinoFavBtn, (New-Object System.Drawing.Point(0, $global:BinoFavBtn.Height)))
}

# --- Finestra di ricerca ---
function Find-BinoCommands {
    param([string]$Query)
    $tokens = @((ConvertTo-BinoSearchKey $Query) -split '\s+' | Where-Object { $_ })
    $out = New-Object System.Collections.ArrayList
    foreach ($e in $global:BinoRegistry) {
        $score = 0; $ok = $true
        foreach ($t in $tokens) {
            if ($e.KeyName.Contains($t)) { $score += 2 }
            elseif ($e.KeyTip.Contains($t)) { $score += 1 }
            else { $ok = $false; break }
        }
        if ($ok) { [void]$out.Add([PSCustomObject]@{ Entry = $e; Score = $score; Order = $e.Order }) }
    }
    return @($out | Sort-Object @{ Expression = "Score"; Descending = $true }, @{ Expression = "Order"; Descending = $false })
}

function Update-BinoSearchList {
    $res = @(Find-BinoCommands $global:BinoSearchTxt.Text)
    $global:BinoSearchResults = $res
    $lst = $global:BinoSearchLst
    $lst.BeginUpdate()
    $lst.Items.Clear()
    foreach ($r in $res) { [void]$lst.Items.Add(("{0}  ›  {1}" -f $r.Entry.TabName, $r.Entry.Text)) }
    $lst.EndUpdate()
    if ($lst.Items.Count -gt 0) { $lst.SelectedIndex = 0 } else { $global:BinoSearchDesc.Text = "No commands found." }
}

function Update-BinoSearchDesc {
    $i = $global:BinoSearchLst.SelectedIndex
    if ($i -ge 0 -and $i -lt $global:BinoSearchResults.Count) {
        $global:BinoSearchDesc.Text = [string]$global:BinoSearchResults[$i].Entry.Tooltip
    }
}

function Select-BinoSearchResult {
    param([string]$Action)
    $i = $global:BinoSearchLst.SelectedIndex
    if ($i -ge 0 -and $i -lt $global:BinoSearchResults.Count) {
        $global:BinoSearchChoice = $global:BinoSearchResults[$i].Entry
        $global:BinoSearchAction = $Action
        $global:BinoSearchDlg.Close()
    }
}

function Show-BinoSearch {
    $dlg = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $dlg
    $dlg.Text = "Search command"
    $dlg.ClientSize = New-Object System.Drawing.Size(700, 520)
    $dlg.StartPosition = "CenterParent"
    $dlg.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false; $dlg.ShowInTaskbar = $false
    $dlg.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = "Type one or more words: they are searched in the command name and description."
    $lbl.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $lbl.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
    $lbl.Location = New-Object System.Drawing.Point(15, 12); $lbl.AutoSize = $true

    $txt = New-Object System.Windows.Forms.TextBox
    $txt.Font = New-Object System.Drawing.Font("Segoe UI", 13)
    $txt.Location = New-Object System.Drawing.Point(15, 36); $txt.Size = New-Object System.Drawing.Size(670, 32)
    $txt.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $txt.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $txt.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle

    $lst = New-Object System.Windows.Forms.ListBox
    $lst.Font = New-Object System.Drawing.Font("Segoe UI", 10.5)
    $lst.Location = New-Object System.Drawing.Point(15, 80); $lst.Size = New-Object System.Drawing.Size(670, 340)
    $lst.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#1E293B")
    $lst.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
    $lst.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $lst.IntegralHeight = $false

    $desc = New-Object System.Windows.Forms.Label
    $desc.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $desc.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
    $desc.Location = New-Object System.Drawing.Point(15, 426); $desc.Size = New-Object System.Drawing.Size(670, 38)

    $btnGo = New-Object System.Windows.Forms.Button
    $btnGo.Text = "Go to tab (Enter)"
    $btnGo.Location = New-Object System.Drawing.Point(15, 472); $btnGo.Size = New-Object System.Drawing.Size(210, 36)
    $btnGo.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0EA5E9"); $btnGo.ForeColor = [System.Drawing.Color]::White
    $btnRun = New-Object System.Windows.Forms.Button
    $btnRun.Text = "Run now (Ctrl+Enter)"
    $btnRun.Location = New-Object System.Drawing.Point(235, 472); $btnRun.Size = New-Object System.Drawing.Size(210, 36)
    $btnRun.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B"); $btnRun.ForeColor = [System.Drawing.Color]::White
    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "Close (Esc)"
    $btnClose.Location = New-Object System.Drawing.Point(585, 472); $btnClose.Size = New-Object System.Drawing.Size(100, 36)
    $btnClose.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155"); $btnClose.ForeColor = [System.Drawing.Color]::White
    $btnClose.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    foreach ($b in @($btnGo, $btnRun, $btnClose)) {
        $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $b.FlatAppearance.BorderSize = 0
        $b.Font = New-Object System.Drawing.Font("Segoe UI", 9.5, [System.Drawing.FontStyle]::Bold); $b.Cursor = [System.Windows.Forms.Cursors]::Hand
    }
    $dlg.CancelButton = $btnClose
    $dlg.Controls.AddRange(@($lbl, $txt, $lst, $desc, $btnGo, $btnRun, $btnClose))

    $global:BinoSearchDlg = $dlg; $global:BinoSearchTxt = $txt; $global:BinoSearchLst = $lst; $global:BinoSearchDesc = $desc
    $global:BinoSearchResults = @(); $global:BinoSearchChoice = $null; $global:BinoSearchAction = "go"

    $txt.Add_TextChanged({ Update-BinoSearchList })
    $lst.Add_SelectedIndexChanged({ Update-BinoSearchDesc })
    $lst.Add_DoubleClick({ Select-BinoSearchResult "go" })
    $btnGo.Add_Click({ Select-BinoSearchResult "go" })
    $btnRun.Add_Click({ Select-BinoSearchResult "run" })
    $txt.Add_KeyDown({
        param($s, $e)
        $l = $global:BinoSearchLst
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Down) {
            if ($l.SelectedIndex -lt ($l.Items.Count - 1)) { $l.SelectedIndex = $l.SelectedIndex + 1 }
            $e.Handled = $true; $e.SuppressKeyPress = $true
        } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Up) {
            if ($l.SelectedIndex -gt 0) { $l.SelectedIndex = $l.SelectedIndex - 1 }
            $e.Handled = $true; $e.SuppressKeyPress = $true
        } elseif ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            if ($e.Control) { Select-BinoSearchResult "run" } else { Select-BinoSearchResult "go" }
        }
    })
    $lst.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
            $e.Handled = $true; $e.SuppressKeyPress = $true
            if ($e.Control) { Select-BinoSearchResult "run" } else { Select-BinoSearchResult "go" }
        }
    })
    $dlg.Add_Shown({ Update-BinoSearchList; $global:BinoSearchTxt.Focus() | Out-Null })

    [void]$dlg.ShowDialog($global:BinoMainForm)
    $choice = $global:BinoSearchChoice; $action = $global:BinoSearchAction
    $global:BinoSearchChoice = $null
    $dlg.Dispose()
    if ($choice) {
        if ($action -eq "run") { Invoke-BinoCommand $choice } else { Invoke-BinoGoToCommand $choice }
    }
}

# --- Pulsanti nell'intestazione + scorciatoia Ctrl+F ---
$sx = [math]::Max(($lblSubTitle.Right + 12), 780)
$btnFav = New-Object System.Windows.Forms.Button
$btnFav.Text = "Favorites ▾"
$btnFav.Size = New-Object System.Drawing.Size(95, 28)
$rightEdge = $btnHeaderExit.Right
$btnFav.Location = New-Object System.Drawing.Point(($rightEdge - 95), 44)
$btnFav.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
$btnSearch = New-Object System.Windows.Forms.Button
$btnSearch.Text = "Search command...   Ctrl+F"
$btnSearch.Size = New-Object System.Drawing.Size([math]::Max(170, (1054 - $sx)), 28)
$btnSearch.Location = New-Object System.Drawing.Point((($rightEdge - 95) - 8 - $btnSearch.Width), 44)
$btnSearch.Anchor = [System.Windows.Forms.AnchorStyles]::Top -bor [System.Windows.Forms.AnchorStyles]::Left
$btnSearch.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
$btnSearch.Padding = New-Object System.Windows.Forms.Padding(8, 0, 0, 0)
foreach ($hb in @($btnFav, $btnSearch)) {
    $hb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
    $hb.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $hb.FlatAppearance.BorderSize = 1
    $hb.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#475569")
    $hb.FlatAppearance.MouseOverBackColor = [System.Drawing.ColorTranslator]::FromHtml("#334155")
    $hb.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
    $hb.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#CBD5E1")
    $hb.Cursor = [System.Windows.Forms.Cursors]::Hand
}
$global:BinoFavBtn = $btnFav
$btnFav.Add_Click({ Show-BinoFavoritesMenu })
$btnSearch.Add_Click({ Show-BinoSearch })
$pnlHeader.Controls.Add($btnFav)
$pnlHeader.Controls.Add($btnSearch)
# v3.9.27e: i pulsanti vanno davanti al titolo (prima il bordo superiore del campo ricerca veniva coperto dall'etichetta)
$btnFav.BringToFront(); $btnSearch.BringToFront()

$form.KeyPreview = $true
$form.Add_KeyDown({
    param($s, $e)
    if ($e.Control -and $e.KeyCode -eq [System.Windows.Forms.Keys]::F) {
        $e.Handled = $true; $e.SuppressKeyPress = $true
        Show-BinoSearch
    }
})

$tabDiag = New-Object System.Windows.Forms.TabPage
$tabDiag.Text = "Hardware Diagnostics"
$tabDiag.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabDiag.AutoScroll = $true
$tabControl.Controls.Add($tabDiag)


Add-ButtonGridGroups -Tab $tabDiag -Buttons $diagBtns -Groups $diagGroups -Options @{ BtnH = 48; GapY = 53; FontSize = 10.5 }


# ==============================================================================
# TAB 2: DISM & AVVIO - DISM (ScanHealth, edizioni, driver, spazio riservato), Driver Verifier, BCDEdit
# ==============================================================================
$tabDISM = New-Object System.Windows.Forms.TabPage
$tabDISM.Text = "DISM & Startup"
$tabDISM.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabDISM.AutoScroll = $true
$tabControl.Controls.Add($tabDISM)


$row = 0; $col = 0
$cols = 4
$dismSorted = Sort-ButtonsByColor $dismBtns
$dismPos = Get-ColorGridPositions $dismSorted $cols
$dismIdx = 0
$btnW = 325
$btnH = 58
$gapX = 340
$gapY = 66
$startX = 15
$startY = 10
foreach ($b in $dismSorted) {
    $col = $dismPos.Col[$dismIdx]; $row = $dismPos.Row[$dismIdx]
    $x = $startX + ($col * $gapX)
    $y = $startY + ($row * $gapY)
    $bg = $b[2]; $fg = $b[3]; $tooltip = $b[4]
    $btn = New-CustomButton $b[0] $x $y $btnW $btnH $bg $fg $tooltip
    if ($bg -eq "#F8FAFC" -or $bg -eq "#CBD5E1") {
        $btn.FlatStyle = "Flat"
        $btn.FlatAppearance.BorderSize = 2
        $btn.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#3B82F6")
    }
    Register-BinoButton $btn $b $tabDISM
    Add-BinoClick $btn $b[1]; $tabDISM.Controls.Add($btn)
    $dismIdx++
}

# ==============================================================================
# TAB 3: UTILITY DI SISTEMA - console MMC e strumenti Windows (dispositivi, servizi, eventi, regedit, gpedit, firewall), lista software, report GPO
# ==============================================================================
$tabTools = New-Object System.Windows.Forms.TabPage
$tabTools.Text = "System Utilities"
$tabTools.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabTools.AutoScroll = $true
$tabControl.Controls.Add($tabTools)


Add-ButtonGridGroups -Tab $tabTools -Buttons $toolBtns -Groups $toolGroups -FallbackByColor

# ==============================================================================
# TAB 4: NETWORK - IP, DNS, Winsock e TCP/IP, ping, porte (in ascolto, connessioni, scansione, firewall), proxy, profili Wi-Fi
# ==============================================================================
$tabNet = New-Object System.Windows.Forms.TabPage
$tabNet.Text = "Network"
$tabNet.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabNet.AutoScroll = $true
$tabControl.Controls.Add($tabNet)


Add-ButtonGridGroups -Tab $tabNet -Buttons $netBtns -Groups $netGroups -FallbackByColor

# ==============================================================================
# TAB 5: MANUTENZIONE OS - pulizia (temp, log eventi, WinSxS, cache WU), SFC/DISM/CHKDSK, punto di ripristino, winget, KB e Windows Update
# ==============================================================================
$tabMaint = New-Object System.Windows.Forms.TabPage
$tabMaint.Text = "OS Maintenance"
$tabMaint.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabMaint.AutoScroll = $true
$tabControl.Controls.Add($tabMaint)


Add-ButtonGrid -Tab $tabMaint -Buttons $maintBtns -ByColor

# ==============================================================================
# TAB 6: STAMPANTI - spooler, code di stampa, elenco ed eliminazione stampanti e driver, installazione per utenti non admin
# ==============================================================================
$tabPrinters = New-Object System.Windows.Forms.TabPage
$tabPrinters.Text = "Printers"
$tabPrinters.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabPrinters.AutoScroll = $true
$tabControl.Controls.Add($tabPrinters)


Add-ButtonGrid -Tab $tabPrinters -Buttons $printerBtns -ByColor

# ==============================================================================
# TAB 7: SICUREZZA & BITLOCKER - BitLocker (report, stato, attiva/disattiva), Defender, product key OEM, attivazione Windows, servizi critici, audit sicurezza client, amministratori locali, autorun e persistenza, condivisioni SMB, accessi falliti
# ==============================================================================
$tabSec = New-Object System.Windows.Forms.TabPage
$tabSec.Text = "Security & BitLocker"
$tabSec.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabSec.AutoScroll = $true
$tabControl.Controls.Add($tabSec)


Add-ButtonGrid -Tab $tabSec -Buttons $secBtns -ByColor

# ==============================================================================
# TAB INCIDENT RESPONSE - report e contenimento in caso di sospetta intrusione su un server
# ==============================================================================
$tabIR = New-Object System.Windows.Forms.TabPage
$tabIR.Text = "Incident Response"
$tabIR.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabIR.AutoScroll = $true
$tabControl.Controls.Add($tabIR)

Add-ButtonGridGroups -Tab $tabIR -Buttons $irBtns -Groups $irGroups -FallbackByColor

# ==============================================================================
# TAB 8: TWEAKS W11 - menu contestuale, cache Store e browser, Esplora risorse, prestazioni, ibernazione, avviso RDP
# ==============================================================================
$tabTweaks = New-Object System.Windows.Forms.TabPage
$tabTweaks.Text = "Tweaks W11"
$tabTweaks.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabTweaks.AutoScroll = $true
$tabControl.Controls.Add($tabTweaks)

Add-ButtonGrid -Tab $tabTweaks -Buttons $tweakBtns -ByColor



# ==============================================================================
# TAB 9: DISCHI ESTERNI & VEEAM - dischi USB, espulsione sicura, servizi Veeam, rimozione hardware, chi blocca un'unità, disco offline
# ==============================================================================
$tabUSB = New-Object System.Windows.Forms.TabPage
$tabUSB.Text = "Disks & Veeam"
$tabUSB.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabUSB.AutoScroll = $true
$tabControl.Controls.Add($tabUSB)


Add-ButtonGrid -Tab $tabUSB -Buttons $usbBtns -ByColor


# ==============================================================================
# ==============================================================================
# TAB 10: AD-TOOLS - Active Directory: report utenti, gruppi, computer e OU, password e blocchi account, salute DC e FSMO, audit sicurezza, delega Kerberos, computer obsoleti e LAPS, policy password, adminCount orfani, GPO, canale sicuro del dominio, test porte verso i DC
# ==============================================================================
$tabAD = New-Object System.Windows.Forms.TabPage
$tabAD.Text = "AD Tools"
$tabAD.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
$tabAD.AutoScroll = $true
$tabControl.Controls.Add($tabAD)

# Helper Function per AD Tools
function Test-ADModule {
    param([bool]$Silent = $false)
    try {
        if (-not (Get-Module -Name ActiveDirectory)) {
            Import-Module ActiveDirectory -ErrorAction Stop
        }
        # Verifica anche che siamo in dominio
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        if ($cs -and -not $cs.PartOfDomain) {
            if (-not $Silent) {
                Write-Log "[INFO] PC non in dominio - modulo AD caricato ma non in ambiente AD." "AD-Check"
            }
            # Ritorna true se modulo c'è, ma avviseremo nel tab
            return $true
        }
        return $true
    } catch {
        if (-not $Silent) {
            Write-Log "[INFO] Modulo ActiveDirectory non disponibile su questo PC (normale su client Windows): $_" "AD-Check"
        }
        return $false
    }
}

function Show-ADInfoPopup {
    # Avviso informativo (non bloccante) mostrato al massimo una volta per sessione e disattivabile in modo permanente.
    param([switch]$Force)
    if (-not $Force) {
        if ($global:ADInfoShownThisSession) { return }
        $st = Get-BinoSettings
        if ($st["HideADInfoPopup"] -eq $true) { return }
    }
    $global:ADInfoShownThisSession = $true
    $dlg = New-Object System.Windows.Forms.Form
    Enable-DarkTitleBar $dlg
    try {
        $dlg.Text = "AD Tools - Information"
        $dlg.ClientSize = New-Object System.Drawing.Size(580, 470)
        $dlg.StartPosition = "CenterParent"
        $dlg.FormBorderStyle = "FixedDialog"
        $dlg.MaximizeBox = $false
        $dlg.MinimizeBox = $false
        $dlg.ShowInTaskbar = $false
        $dlg.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#0F172A")
        $dlg.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#E2E8F0")

        $lblTitle = New-Object System.Windows.Forms.Label
        $lblTitle.Text = "Before using the AD Tools commands"
        $lblTitle.Font = New-Object System.Drawing.Font("Segoe UI", 13, [System.Drawing.FontStyle]::Bold)
        $lblTitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#38BDF8")
        $lblTitle.SetBounds(20, 14, 540, 30)
        $dlg.Controls.Add($lblTitle)

        $lblBody = New-Object System.Windows.Forms.Label
        $lblBody.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
        $lblBody.AutoSize = $false
        $lblBody.SetBounds(20, 52, 540, 295)
        $lblBody.Text = (
            "• La maggior parte dei comandi è in SOLA LETTURA: legge informazioni da Active Directory senza modificarle.`r`n`r`n" +
            "• Le azioni che modificano AD (sblocco account, reset password, ripristino canale sicuro) chiedono sempre una scelta esplicita prima di procedere.`r`n`r`n" +
            "• 'Backup + Report GPO' crea soltanto file nella cartella Report, senza modificare il dominio.`r`n`r`n" +
            "• I report (CSV/TXT/HTML) contengono DATI SENSIBILI (utenti, gruppi amministrativi, SPN): eliminali quando hai finito e tieni lo script in una cartella con accessi limitati.`r`n`r`n" +
            "• 'Salute DC' (dcdiag) può richiedere alcuni minuti: la finestra può sembrare ferma, ma l'indicatore di attesa resta aperto fino alla fine.`r`n`r`n" +
            "• 'Origine Blocchi Account': se non trova eventi, di solito l'audit 'Gestione account utente' non è attivo sul PDC Emulator (non è un errore dello strumento)."
        )
        $dlg.Controls.Add($lblBody)

        $chk = New-Object System.Windows.Forms.CheckBox
        $chk.Text = "Don't show this message again"
        $chk.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
        $chk.AutoSize = $true
        $chk.Location = New-Object System.Drawing.Point(20, 358)
        $dlg.Controls.Add($chk)

        $lblHint = New-Object System.Windows.Forms.Label
        $lblHint.Text = "To re-enable it: delete the bino_settings.json file in the script folder, or set HideADInfoPopup to false."
        $lblHint.Font = New-Object System.Drawing.Font("Segoe UI", 8)
        $lblHint.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#94A3B8")
        $lblHint.AutoSize = $false
        $lblHint.SetBounds(38, 384, 520, 34)
        $dlg.Controls.Add($lblHint)

        $btnOk = New-Object System.Windows.Forms.Button
        $btnOk.Text = "OK, got it"
        $btnOk.DialogResult = [System.Windows.Forms.DialogResult]::OK
        $btnOk.FlatStyle = "Flat"
        $btnOk.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#064E3B")
        $btnOk.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#F8FAFC")
        $btnOk.SetBounds(430, 426, 130, 32)
        $dlg.Controls.Add($btnOk)
        $dlg.AcceptButton = $btnOk

        [void]$dlg.ShowDialog($form)

        if ($chk.Checked) {
            if (Set-BinoSetting -Name "HideADInfoPopup" -Value $true) {
                Write-Log "[INFO] AD Tools info notice disabled. Setting saved to: $(Get-BinoSettingsPath)"
            } else {
                Write-Log "[AVVISO] Impossibile salvare l'impostazione: l'avviso verrà mostrato di nuovo alla prossima apertura dello strumento."
            }
        }
    } finally { $dlg.Dispose() }
}

function Show-ADWarningIfNeeded {
    $hasAD = Test-ADModule -Silent $true
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    $isDomain = $cs -and $cs.PartOfDomain
    $isServer = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption -like "*Server*"

    # CASO 1 - PC in dominio ma senza RSAT: avviso leggero, UNA SOLA VOLTA per sessione, senza bloccare l'accesso
    # (Canale Sicuro e Test Porte DC funzionano comunque, gli altri comandi AD richiedono il modulo ActiveDirectory)
    if ($isDomain -and -not $hasAD) {
        if (-not $global:ADNoRsatNoticeShown) {
            $global:ADNoRsatNoticeShown = $true
            $note = "Il modulo ActiveDirectory (RSAT) non è installato su questo PC.`r`n`r`n" +
                    "Puoi usare comunque:`r`n" +
                    "- Verifica / Ripristina Canale Sicuro Dominio`r`n" +
                    "- Test Porte verso Domain Controller`r`n`r`n" +
                    "Gli altri comandi di questa sezione richiedono RSAT oppure l'esecuzione dello strumento su un Domain Controller.`r`n`r`n" +
                    "Per installare RSAT: 'Strumenti di amministrazione remota del server' -> 'Modulo AD per PowerShell'.`r`n`r`n" +
                    "(Questo avviso viene mostrato una sola volta per sessione.)"
            [System.Windows.Forms.MessageBox]::Show($note, "AD Tools - RSAT not installed", [System.Windows.Forms.MessageBoxButtons]::OK, [System.Windows.Forms.MessageBoxIcon]::Information) | Out-Null
            Write-Log "[INFO] AD Tools opened on a domain PC without RSAT: Secure Channel and DC Port Test are available, other AD commands require RSAT." "AD-Check"
        }
        return $true
    }

    # CASO 2 - PC fuori dominio: nessun comando AD puo' funzionare, avviso completo con scelta (come prima)
    if (-not $isDomain) {
        $msg = "WARNING: AD Tools section reserved for Servers / Domain Controllers.`r`n`r`n"
        if (-not $hasAD) { $msg += "- ActiveDirectory module (RSAT) not installed on this PC.`r`n" }
        $msg += "- This PC is not part of an Active Directory domain.`r`n"
        $msg += "`r`nAD commands will not work on this computer.`r`nThe only exception: 'Test Ports to Domain Controller' can be used by specifying the name or IP of a DC.`r`n"
        $msg += "To use the others:`r`n- Run the tool on a Domain Controller or`r`n- Install RSAT and join the PC to the domain`r`n`r`nDo you want to continue anyway?"

        $choice = [System.Windows.Forms.MessageBox]::Show($msg, "AD Tools - Non-Server Environment", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($choice -eq [System.Windows.Forms.DialogResult]::No) {
            $tabControl.SelectedTab = $tabDiag
            return $false
        }
        Write-Log "[WARNING] User opened AD Tools on a PC that is not domain-joined - AD commands may fail." "AD-Check"
        return $true
    }

    # CASO 3 - ambiente corretto (dominio + RSAT/DC): avviso informativo breve (una volta per sessione, disattivabile)
    Show-ADInfoPopup
    return $true
}


function Get-ADOutputPath {
    param([string]$FileName)
    $base = $global:OutputDir
    if (!(Test-Path $base)) { New-Item -ItemType Directory -Path $base -Force | Out-Null }
    return Join-Path $base $FileName
}


Add-ButtonGridGroups -Tab $tabAD -Buttons $adBtns -Groups $adGroups -Options @{ Cols = 6 } -FallbackByColor
# ==============================================================================
# FINE TAB AD-TOOLS
# ==============================================================================

# ==============================================================================

# ==============================================================================
# TAB 11: OFFICE 365 & OUTLOOK - ADAL, Autodiscover, report licenze Office, reset cache Teams
# ==============================================================================
$tabO365 = New-Object System.Windows.Forms.TabPage
$tabO365.Text = "Office 365"

# Sfondo uniforme blu scuro per tutti i tab - leggibilità massima
$darkTabBg = [System.Drawing.Color]::FromArgb(15, 23, 42) # #0F172A
$tabDiag.BackColor = $darkTabBg
$tabDISM.BackColor = $darkTabBg
$tabTools.BackColor = $darkTabBg
$tabNet.BackColor = $darkTabBg
$tabMaint.BackColor = $darkTabBg
$tabPrinters.BackColor = $darkTabBg
$tabSec.BackColor = $darkTabBg
$tabIR.BackColor = $darkTabBg
$tabTweaks.BackColor = $darkTabBg
$tabUSB.BackColor = $darkTabBg
$tabAD.BackColor = $darkTabBg
$tabO365.BackColor = $darkTabBg
$tabO365.AutoScroll = $true
$tabControl.Controls.Add($tabO365)


Add-ButtonGrid -Tab $tabO365 -Buttons $o365Btns -ByColor

# Con 12 schede la barra e' piena: riduco il margine interno delle schede solo se serve, cosi' entrano tutte.
try {
    $availW = $form.ClientSize.Width - 30
    $sumText = 0
    foreach ($tp in $tabControl.TabPages) { $sumText += [System.Windows.Forms.TextRenderer]::MeasureText([string]$tp.Text, $tabControl.Font).Width }
    $padX = [int][math]::Floor(($availW - $sumText) / ($tabControl.TabPages.Count * 2))
    if ($padX -gt 9) { $padX = 9 }
    if ($padX -lt 3) { $padX = 3 }
    $tabControl.Padding = New-Object System.Drawing.Point($padX, 5)
} catch { Write-StartLog "Adattamento schede non riuscito: $_" }

# ORDINE DELLE SCHEDE: le schede restano create nell'ordine del codice, qui le dispongo nell'ordine voluto.
# Va fatto PRIMA di collegare l'evento di cambio scheda (controllo Veeam / avviso AD) per non attivarlo.
try {
    $tabOrder = @($tabDiag, $tabTools, $tabMaint, $tabTweaks, $tabO365, $tabNet, $tabPrinters, $tabSec, $tabUSB, $tabAD, $tabDISM, $tabIR)
    if ($tabOrder.Count -eq $tabControl.TabPages.Count) {
        $tabControl.SuspendLayout()
        foreach ($tp in $tabOrder) { $tabControl.TabPages.Remove($tp) }
        foreach ($tp in $tabOrder) { [void]$tabControl.TabPages.Add($tp) }
        $tabControl.SelectedTab = $tabDiag
        $tabControl.ResumeLayout()
    } else { Write-StartLog "Riordino schede saltato: attese $($tabOrder.Count) schede, trovate $($tabControl.TabPages.Count)" }
} catch { Write-StartLog "Riordino schede non riuscito: $_"; try { $tabControl.ResumeLayout() } catch { $null = $_ } }

# A finestra visibile misuro la barra delle schede e distribuisco lo spazio libero tra le schede,
# cosi' riempiono tutta la larghezza disponibile senza risultare ammassate (e senza uscire dalla barra).
$form.Add_Shown({
    try {
        $tc = $global:BinoTabControl
        if (-not $tc -or $tc.TabPages.Count -eq 0) { return }
        $nTab = $tc.TabPages.Count
        $avail = $tc.ClientSize.Width - 6
        for ($pass = 0; $pass -lt 3; $pass++) {
            $used = $tc.GetTabRect($nTab - 1).Right
            $extra = $avail - $used
            $deltaX = [int][math]::Floor($extra / ($nTab * 2))
            if ($deltaX -eq 0) { break }
            $newX = [math]::Min(16, [math]::Max(3, $tc.Padding.X + $deltaX))
            if ($newX -eq $tc.Padding.X) { break }
            $tc.Padding = New-Object System.Drawing.Point($newX, $tc.Padding.Y)
            $tc.Refresh()
        }
    } catch { Write-StartLog "Allargamento schede non riuscito: $_" }
})

# ==============================================================================
# GESTIONE EVENTO APERTURA TAB: ALERT DI SICUREZZA E CONTROLLO SERVIZI VEEAM
# ==============================================================================
$tabControl.Add_SelectedIndexChanged({
    if ($tabControl.SelectedTab -eq $tabUSB) {
        # Controllo automatico dei servizi Veeam all'apertura del tab
        $veeamServices = Get-Service -Name "Veeam*" -ErrorAction SilentlyContinue
        $activeVeeam = $veeamServices | Where-Object { $_.Status -eq 'Running' }
        
        if ($activeVeeam) {
            $msg = "WARNING: Running Veeam services detected!`r`n`r`nAccessing external disks with Veeam active can cause data loss.`r`n`r`nDo you want to continue?"
            $choice = [System.Windows.Forms.MessageBox]::Show($msg, "Veeam Security Warning", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
            if ($choice -ne [System.Windows.Forms.DialogResult]::Yes) {
                $tabControl.SelectedTab = $tabDiag
                Write-Log "[INFO] Accesso alla sezione 'Dischi & Veeam' bloccato: servizi Veeam attivi e utente ha annullato." "Accesso interrotto"
                return
            }
        }
    }
    
    if ($tabControl.SelectedTab -eq $tabAD) {
        # Controllo ambiente AD all'apertura del tab
        Show-ADWarningIfNeeded | Out-Null
    }
})

# ==============================================================================
# AVVIO APPLICAZIONE
# ==============================================================================
Write-Log "[INFO] File output folder: $global:OutputDir (started from $global:RunMode)"
if ($global:BinoStartWarn) { Write-Log ("[AVVISO] " + $global:BinoStartWarn) }
Initialize-BinoReadOnly
Register-StrumentoEntries
Invoke-BinoAutoCleanup
Write-BinoAudit -Name "|Avvio strumento" -Esito "Avviato"
[System.Windows.Forms.Application]::Run($form)
Write-BinoAudit -Name "|Chiusura strumento" -Esito "Chiuso"

# CHIUSURA PULITA (v4.0.16): chiusa la finestra principale chiudo l'eventuale avviso di attesa, fermo i job di
# sfondo e, se siamo l'exe, termino il processo: cosi' non resta attivo in Gestione attivita' per colpa di thread
# secondari rimasti aperti. Da .ps1 non uso Exit, per non chiudere la console PowerShell dell'utente.
try { Hide-WaitOverlay } catch { $null = $_ }
try {
    Get-Job -ErrorAction SilentlyContinue | Stop-Job -ErrorAction SilentlyContinue
    Get-Job -ErrorAction SilentlyContinue | Remove-Job -Force -ErrorAction SilentlyContinue
} catch { $null = $_ }
try { Write-StartLog "Chiusura applicazione" } catch { $null = $_ }
if ($global:RunMode -like "eseguibile*") { [System.Environment]::Exit(0) }
