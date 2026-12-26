# A window for the settings people change most, and live controls for a running match.
# Double-click "Easy Settings.bat" to open it.
# It edits server.ini and news.json of BattleCat-Server, and of the built server once there is one.
param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Drawing
# The console is hidden, so a problem at the start needs a window of its own.
trap { if (-not $SelfTest) { [void][Windows.MessageBox]::Show("Easy Settings could not open.`n`n$($_.Exception.Message)", 'Easy Settings') }; break }
$repo = Join-Path $PSScriptRoot 'BattleCat-Server'
# The built server keeps its own copies, so every save goes to both.
$script:servers = @("$repo\output\server", "$repo\server" | Where-Object { Test-Path -LiteralPath "$_\server.ini" })
$utf8 = New-Object Text.UTF8Encoding $false
if (-not $script:servers) { throw "BattleCat-Server was not found next to this file." }

function Read-Ini([string]$key) {
    $text = [IO.File]::ReadAllText("$($script:servers[0])\server.ini")
    $found = [regex]::Match((Hide-Playlists $text), "(?im)^[ \t]*$key[ \t]*=[ \t]*(.*?)[ \t]*\r?$")
    if ($found.Success) { $found.Groups[1].Value } else { '' }
}

# [Playlist ...] sections have their own Name, so they are left out.
function Hide-Playlists([string]$text) { [regex]::Replace($text, '(?ims)^\[playlist [^\r\n]*\].*?(?=^\[|\z)', '') }

function Write-Ini([string]$file, [string]$section, [string]$key, [string]$value) {
    $lines = [Collections.Generic.List[string]]([IO.File]::ReadAllText($file) -split '\r?\n')
    $current = ''; $header = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[(.+)\]\s*$') {
            $current = $Matches[1]
            if ($current -eq $section) { $header = $i }
        } elseif ($current -eq $section -and $lines[$i] -match "^\s*$key\s*=") {
            $lines[$i] = "$key=$value"
            [IO.File]::WriteAllText($file, ($lines -join "`r`n"), $utf8)
            return
        }
    }
    if ($header -ge 0) { $lines.Insert($header + 1, "$key=$value") }
    else { $lines.Insert(0, "[$section]"); $lines.Insert(1, "$key=$value"); $lines.Insert(2, '') }
    [IO.File]::WriteAllText($file, ($lines -join "`r`n"), $utf8)
}

# A value that cannot be saved: the window opens its page and marks it.
function Stop-Save([string]$page, [string]$control, [string]$message) { $script:failed = @{ Page = $page; Control = $control }; throw $message }

function Read-Text($value) { if ($value -is [string]) { $value } elseif ($value) { $value.en } else { '' } }

# --- News: up to four items, each with its own picture ---
$script:newsSlots = 4
$script:newsPicture = 'news-background.png'
$places = [ordered]@{ 'News feed and popup' = @('Main menu', 'Popup'); 'News feed only' = @('Main menu'); 'Popup only' = @('Popup') }

# An item without dates of its own runs from the past to 2099. The file holds UTC, the window this PC's time.
$always = @{ From = '2026-01-01T00:00:00Z'; Until = '2099-01-01T00:00:00Z' }
function ConvertTo-Local($text) { [DateTimeOffset]::Parse([string]$text, [Globalization.CultureInfo]::InvariantCulture, 'AssumeUniversal').LocalDateTime }
function ConvertTo-Moment([string]$day, [string]$time) {
    $moment = [DateTime]::MinValue
    if ([DateTime]::TryParseExact("$day $time", [string[]]('yyyy-MM-dd HH:mm', 'yyyy-MM-dd H:mm'), [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$moment)) { $moment } else { $null }
}
function ConvertTo-Stamp([DateTime]$moment) { $moment.ToUniversalTime().ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }

function Read-NewsFile([string]$server) { @(([IO.File]::ReadAllText("$server\backend\config\news.json") | ConvertFrom-Json).news | Where-Object { $_ }) }

function Read-News {
    $items = @(Read-NewsFile $script:servers[0] | Select-Object -First $script:newsSlots)
    for ($i = 0; $i -lt $script:newsSlots; $i++) {
        $item = if ($i -lt $items.Count) { $items[$i] } else { $null }
        $where = @($item.placements)
        $place = if ($where -contains 'Main menu' -and $where -contains 'Popup') { 0 } elseif ($where -contains 'Popup') { 2 } elseif ($where -contains 'Main menu') { 1 } else { 0 }
        $from = [DateTime]::Today; $until = $from.AddDays(7); $timed = $false
        if ($item) {
            $start = ConvertTo-Local $item.publishedAt; $end = ConvertTo-Local $item.expiresAt
            $timed = $end.Year -lt 2098 -or $start -gt [DateTime]::Now
            if ($timed) { $from = $start; $until = $end }
        }
        @{ Timed = $timed; FromDay = $from.ToString('yyyy-MM-dd'); FromTime = $from.ToString('HH:mm'); UntilDay = $until.ToString('yyyy-MM-dd'); UntilTime = $until.ToString('HH:mm')
           Title = [string](Read-Text $item.title); Body = ([string](Read-Text $item.body) -replace '\r?\n', "`r`n"); Enabled = [bool]($item -and $item.enabled -ne $false)
           Image = [string]$(if ($item) { Read-Text $item.image } else { $script:newsPicture }); Place = $place; Source = '' }
    }
}

function Test-News($items) {
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        if ($item.Enabled -and (-not $item.Title.Trim() -or -not $item.Body.Trim())) { Stop-Save News "News $i" "News item $($i + 1): enter a title and a text, or switch the item off." }
        if ($item.Title.Trim().Length -gt 160 -or $item.Body.Trim().Length -gt 3000) { Stop-Save News "News $i" "News item $($i + 1): the title can have 160 characters and the text 3000." }
        if ($item.Timed) {
            $from = ConvertTo-Moment $item.FromDay $item.FromTime; $until = ConvertTo-Moment $item.UntilDay $item.UntilTime
            if (-not $from -or -not $until) { Stop-Save News "News $i" "News item $($i + 1): choose two days, and times such as 18:00." }
            if ($until -le $from) { Stop-Save News "News $i" "News item $($i + 1): it has to end after it starts." }
        }
    }
}

# Fills the game's 2:1 news picture with the chosen one, cutting off what does not fit.
function Convert-Picture([string]$source, [string]$target) {
    $picture = [Drawing.Image]::FromFile($source)
    $canvas = New-Object Drawing.Bitmap 1774, 887
    try {
        $graphics = [Drawing.Graphics]::FromImage($canvas)
        $graphics.InterpolationMode = 'HighQualityBicubic'; $graphics.PixelOffsetMode = 'HighQuality'
        $scale = [math]::Max(1774 / $picture.Width, 887 / $picture.Height)
        $width = $picture.Width * $scale; $height = $picture.Height * $scale
        $graphics.Clear([Drawing.Color]::Black)
        $graphics.DrawImage($picture, [single]((1774 - $width) / 2), [single]((887 - $height) / 2), [single]$width, [single]$height)
        $graphics.Dispose()
        $encoder = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
        $quality = New-Object Drawing.Imaging.EncoderParameters 1
        $quality.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]90)
        $canvas.Save($target, $encoder, $quality)
    } finally { $canvas.Dispose(); $picture.Dispose() }
}

function Save-Pictures($items) {
    for ($i = 0; $i -lt $items.Count; $i++) {
        if (-not $items[$i].Source) { continue }
        # A new name each time, so the game does not show an older picture it kept.
        $name = "news-$($i + 1)-$(Get-Date -Format 'yyyyMMddHHmmss').jpg"
        foreach ($server in $script:servers) {
            [void][IO.Directory]::CreateDirectory("$server\backend\assets\news")
            Convert-Picture $items[$i].Source "$server\backend\assets\news\$name"
        }
        $items[$i].Image = $name; $items[$i].Source = ''
    }
}

function Write-News([string]$server, $items) {
    $old = @(Read-NewsFile $server)
    $rest = @($old | Select-Object -Skip $script:newsSlots)
    $used = @($rest | ForEach-Object { [string]$_.id })
    $news = @()
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        if (-not $item.Title.Trim()) { continue }
        $id = if ($i -lt $old.Count) { [string]$old[$i].id } else { '' }
        for ($next = 1; -not $id -or $used -contains $id; $next++) { $id = [string]$next }
        $used += $id
        $news += [ordered]@{ id = $id; enabled = [bool]$item.Enabled; title = $item.Title.Trim(); body = $item.Body.Trim(); image = $item.Image
            publishedAt = $(if ($item.Timed) { ConvertTo-Stamp (ConvertTo-Moment $item.FromDay $item.FromTime) } else { $always.From })
            expiresAt = $(if ($item.Timed) { ConvertTo-Stamp (ConvertTo-Moment $item.UntilDay $item.UntilTime) } else { $always.Until }); placements = @(@($places.Values)[$item.Place]) }
    }
    [IO.File]::WriteAllText("$server\backend\config\news.json", (@{ news = @($news) + $rest } | ConvertTo-Json -Depth 20), $utf8)
}

# Every number setting: its page and card there, label, hint, range and default. "Normal" keeps the original game's value.
function New-Number($Page, $Card, $Section, $Key, $Label, $Hint, $Min, $Max, $Default = '1', [switch]$Whole) {
    @{ Page = $Page; Card = $Card; Section = $Section; Key = $Key; Label = $Label; Hint = $Hint; Min = $Min; Max = $Max; Default = $Default; Whole = [bool]$Whole }
}
$numbers = @(
    New-Number XP 'Multiply all XP' Progression PlayerXpMultiplier 'Player XP' '2 = double, 1 = normal' 0 100
    New-Number XP 'Multiply all XP' Progression WeaponXpMultiplier 'Weapon XP' '2 = double, 1 = normal' 0 100
    New-Number XP 'Multiply all XP' Progression CharacterXpMultiplier 'Character XP' '2 = double, 1 = normal' 0 100
    New-Number XP 'Player XP per match' Gameplay ExtraKillXp 'Extra for every kill' '0 = nothing extra' 0 100000 '0' -Whole
    New-Number XP 'Player XP per match' Gameplay ExtraHeadshotXp 'Extra for every headshot kill' 'On top of the extra for a kill' 0 100000 '0' -Whole
    New-Number XP 'Player XP per match' Gameplay WinXp 'For winning' 'Normal = 500' 0 100000 'Normal' -Whole
    New-Number XP 'Player XP per match' Gameplay MatchXp 'For finishing' 'Normal = 1000' 0 100000 'Normal' -Whole
    New-Number Combat 'Damage and health' Gameplay DamageMultiplier 'Damage' '2 = double, 0.5 = longer fights' 0 100
    New-Number Combat 'Damage and health' Gameplay HeadshotDamageMultiplier 'Headshot damage' '2 = double, on top of the damage above' 0 100
    New-Number Combat 'Damage and health' Gameplay PlayerHealth 'Player health' 'Normal = 100' 1 10000 'Normal' -Whole
    New-Number Combat 'Damage and health' Gameplay RespawnSeconds 'Respawn time' 'Seconds, 0.5 = almost at once' 0.5 60 'Normal'
    New-Number Combat 'Abilities and ammo' Gameplay UltimateChargeMultiplier 'Ultimate charge speed' '3 = three times as fast' 0 100
    New-Number Match 'Score to win' Gameplay TeamDeathmatchScore 'Team Deathmatch' 'Normal = 100' 1 100000 'Normal' -Whole
    New-Number Match 'Score to win' Gameplay DominationScore 'Domination' 'Normal = 750' 1 100000 'Normal' -Whole
    New-Number Match 'Score to win' Gameplay OccupyScore 'Occupy' 'Normal = 250' 1 100000 'Normal' -Whole
    New-Number Match 'Score to win' Gameplay HotShotScore 'Hot Shot' 'Normal = 125' 1 100000 'Normal' -Whole
    New-Number Match 'Time, rounds and teams' Gameplay MatchMinutes 'Match length' 'Minutes, in modes without rounds' 0.5 240 'Normal'
    New-Number Match 'Time, rounds and teams' Gameplay RoundMinutes 'Round length' 'Minutes, in modes with rounds' 0.5 240 'Normal'
    New-Number Match 'Time, rounds and teams' Gameplay RoundsToWin 'Rounds to win' '2 to 10, in Bomb!, Defuse and Team Elimination' 2 10 'Normal' -Whole
    New-Number Match 'Time, rounds and teams' Gameplay PlayersPerTeam 'Players per team' '1 to 6, bots included' 1 6 'Normal' -Whole
    New-Number Bots 'How good they are' Gameplay BotAccuracy 'Aim' '2 = twice as accurate, 0.5 = worse' 0.1 100
    New-Number Bots 'How good they are' Gameplay BotReactionSpeed 'Reactions' '2 = twice as fast, 0.5 = slower' 0.1 100
    New-Number Bots 'How good they are' Gameplay BotDamageMultiplier 'Damage' '2 = their hits hurt twice as much' 0 100
    New-Number Special 'Zombies in Practice' Gameplay ZombieHealthMultiplier 'Zombie health' '2 = twice as tough' 0.1 100
    New-Number Special 'Zombies in Practice' Gameplay ZombieDamageMultiplier 'Zombie damage' '0 = bites do nothing' 0 100
    New-Number Special 'Zombies in Practice' Gameplay ZombieCountMultiplier 'Zombies per wave' '2 = twice as many' 0.1 100
    New-Number Special 'Zombies in Practice' Gameplay ZombieStartWave 'First wave' '1 to 100, later waves are bigger' 1 100 '1' -Whole
    New-Number Schedule 'Bonus XP' Events XpEventMultiplier 'Multiply XP by' '2 = double, on top of the XP page' 0 100 '2'
)
# Settings with a fixed list of answers, and yes/no settings.
$lists = @(
    @{ Page = 'Special'; Card = 'Special rules'; Section = 'Gameplay'; Key = 'SpecialMode'; Label = 'Special mode'; Hint = 'Explained below'; Default = 'Off'; Items = [ordered]@{ Off = 'Off'; GunGame = 'Gun Game'; Juggernaut = 'Juggernaut'; Infected = 'Infected'; OneInTheChamber = 'One in the Chamber' } }
    @{ Page = 'Special'; Card = 'Special rules'; Section = 'Gameplay'; Key = 'WeaponSet'; Label = 'Weapons'; Hint = 'What players can choose from'; Default = 'Normal'; Items = [ordered]@{ Normal = 'Normal'; Snipers = 'Snipers only'; Shotguns = 'Shotguns only'; Pistols = 'Pistols only'; SMGs = 'SMGs only'; LMGs = 'LMGs only'; Rifles = 'Rifles only' } }
    @{ Page = 'Special'; Card = 'Zombies in Practice'; Section = 'Practice'; Key = 'ZombieHorde'; Label = 'Zombie waves'; Hint = 'In the Practice range'; Default = 'RabbidHunt'; Items = [ordered]@{ Off = 'Off'; RabbidHunt = 'Hidden (find the Rabbids)'; Ready = 'Ready to start' } }
)
$switches = @(
    @{ Page = 'Combat'; Card = 'Abilities and ammo'; Key = 'UnlimitedAbilities'; Label = 'Unlimited abilities and ultimates'; Hint = 'No waiting between uses' }
    @{ Page = 'Combat'; Card = 'Abilities and ammo'; Key = 'EndlessAmmo'; Label = 'Endless spare ammo'; Hint = 'You still reload' }
    @{ Page = 'Special'; Card = 'Special rules'; Key = 'NoAbilities'; Label = 'No abilities'; Hint = 'Ultimates stay' }
)
# The game's own daily challenges: label, and how many it asks for as easy, medium and hard.
$dailies = [ordered]@{
    Random = @('Random every day'); Headshots = @('Headshot kills', 5, 10, 15); Assists = @('Assists', 15, 30, 45); MeleeKills = @('Melee kills', 1, 2, 3)
    AssaultRifleKills = @('Assault rifle kills', 10, 20, 30); SmgKills = @('SMG kills', 10, 20, 30); LmgKills = @('LMG kills', 5, 10, 15)
    MarksmanKills = @('Marksman rifle kills', 5, 10, 15); SniperKills = @('Sniper kills', 5, 10, 15); ShotgunKills = @('Shotgun kills', 5, 10, 15); PistolKills = @('Pistol kills', 1, 3, 6)
    Damage = @('Damage', 5000, 10000, 20000); AbilityDamage = @('Damage with abilities', 150, 350, 750); Healing = @('Healing', 250, 500, 1000); DamageBlocked = @('Damage blocked', 300, 1000, 2000)
    ObjectiveScore = @('Objective score', 1500, 3500, 5500); MatchesPlayed = @('Matches finished', 2, 4, 6); MatchesWon = @('Matches won', 1, 2, 3)
    TeamDeathmatches = @('Team Deathmatch matches', 1, 2, 3); Dominations = @('Domination matches', 1, 2, 3); HotShots = @('Hot Shot matches', 1, 2, 3)
}
$difficulties = [ordered]@{ Easy = 5000; Medium = 7500; Hard = 10000 }
foreach ($level in $difficulties.Keys) {
    $numbers += New-Number Challenges "$level challenge" Challenges "Daily${level}Target" 'How many' '' 1 1000000 'Normal' -Whole
    $numbers += New-Number Challenges "$level challenge" Challenges "Daily${level}Xp" 'Bonus XP' "Normal = $($difficulties[$level])" 0 1000000 'Normal' -Whole
    $kinds = [ordered]@{}; foreach ($kind in $dailies.Keys) { $kinds[$kind] = $dailies[$kind][0] }
    $lists += @{ Page = 'Challenges'; Card = "$level challenge"; Section = 'Challenges'; Key = "Daily$level"; Label = 'What to do'; Hint = ''; Default = 'Random'; Items = $kinds }
}
$categories = 'Weapons', 'WeaponSkins', 'Factions', 'Characters', 'Outfits', 'Reticles', 'PlayerCards', 'Badges', 'Poses', 'Emojis', 'EmojiPacks'

function Test-Number($field, [string]$text) {
    if ($field.Default -eq 'Normal' -and $text -eq 'Normal') { return }
    $number = 0.0
    $pattern = if ($field.Whole) { '^\d+$' } else { '^\d+(\.\d+)?$' }
    $ok = $text -match $pattern -and [double]::TryParse($text, 'Float', [Globalization.CultureInfo]::InvariantCulture, [ref]$number)
    if ($ok -and $number -ge $field.Min -and $number -le $field.Max) { return }
    $kind = if ($field.Whole) { 'a whole number' } else { 'a number' }
    $normal = if ($field.Default -eq 'Normal') { 'Normal, or ' } else { '' }
    Stop-Save $field.Page $field.Key "$($field.Card), $($field.Label.ToLower()): enter $normal$kind from $($field.Min) to $($field.Max)."
}

function Get-BotNames([string]$text) {
    $names = @($text -split '[,\r\n]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    if ($names.Count -gt 64 -or @($names | Where-Object { $_.Length -gt 24 }).Count -or @($names | Select-Object -Unique).Count -ne $names.Count) {
        Stop-Save Bots BotNames 'Use up to 64 different bot names of at most 24 characters each.'
    }
    $names -join ', '
}

# Bots of your own: Name:Style:Skill:Side for each, as server.ini keeps them.
$squadStyles = [ordered]@{ Any = 'Any style'; Rusher = 'Rusher'; Sniper = 'Sniper'; Camper = 'Camper'; Flanker = 'Flanker'; Bodyguard = 'Bodyguard' }
$squadSkills = [ordered]@{ Any = 'Any skill'; Weak = 'Weak'; Medium = 'Medium'; Strong = 'Strong' }
$squadSides = [ordered]@{ Any = 'Either team'; Friend = 'With you'; Enemy = 'Against you' }
function Test-Squad([string]$text) {
    $names = @($text -split ',' | ForEach-Object { ($_ -split ':')[0].Trim() } | Where-Object { $_ })
    if ($text.Trim() -and @($text -split ',' | Where-Object { -not ($_ -split ':')[0].Trim() }).Count) { Stop-Save Bots BotSquad 'Give every bot of your own a name, or remove it.' }
    if (@($names | Select-Object -Unique).Count -ne $names.Count) { Stop-Save Bots BotSquad 'Give each of your own bots a different name.' }
}

function Test-Times([string]$from, [string]$to) {
    if ($from -notmatch '^([01]?\d|2[0-3]):[0-5]\d$' -or $to -notmatch '^(([01]?\d|2[0-3]):[0-5]\d|24:00)$') { Stop-Save Schedule EventFrom 'Bonus XP: enter times such as 18:00 and 23:00.' }
}

function Save-All($v) {
    foreach ($field in $numbers) { Test-Number $field $v.Numbers[$field.Key] }
    if (-not $v.Name.Trim() -or $v.Name -match '[\r\n]') { Stop-Save Home Name 'Enter a server name.' }
    Test-News $v.News
    $names = Get-BotNames $v.BotNames
    Test-Squad $v.BotSquad
    if ($v.NetworkOn -and $v.Pin -notmatch '^[\w-]{4,32}$') { Stop-Save Studio StudioPin 'Choose a PIN of 4 to 32 letters or digits for your phone.' }
    Test-Times $v.EventFrom $v.EventTo
    if ($v.Webhook -and $v.Webhook -notmatch '^https://(canary\.|ptb\.)?discord(app)?\.com/api/(v\d+/)?webhooks/\d+/[\w-]+$') {
        Stop-Save Discord Webhook 'That is not a Discord webhook address. Copy it from Discord again, or leave the box empty.'
    }
    $chosen = @($difficulties.Keys | ForEach-Object { $v.Lists["Daily$_"] } | Where-Object { $_ -ne 'Random' })
    if (@($chosen | Select-Object -Unique).Count -ne $chosen.Count) { Stop-Save Challenges DailyHard 'Choose a different daily challenge for each difficulty.' }
    Test-Playlists $v.Playlists
    Save-Pictures $v.News
    $script:playlistsChanged = Save-Playlists $v.Playlists
    Write-Schedule $v.Schedule
    foreach ($server in $script:servers) {
        $ini = "$server\server.ini"
        Write-Ini $ini 'Server' 'Name' $v.Name.Trim()
        foreach ($field in $numbers) { Write-Ini $ini $field.Section $field.Key $v.Numbers[$field.Key] }
        foreach ($list in $lists) { Write-Ini $ini $list.Section $list.Key $v.Lists[$list.Key] }
        foreach ($switch in $switches) { Write-Ini $ini 'Gameplay' $switch.Key ([string][bool]$v.Switches[$switch.Key]).ToLower() }
        Write-Ini $ini 'Gameplay' 'BotNames' $names
        Write-Ini $ini 'Gameplay' 'BotSquad' $v.BotSquad
        Write-Ini $ini 'Studio' 'MenuText' $v.MenuText
        Write-Ini $ini 'Studio' 'HomeNetwork' ([string][bool]$v.NetworkOn).ToLower()
        Write-Ini $ini 'Matches' 'Bots' $v.Bots
        Write-Ini $ini 'Events' 'XpEventDays' ($v.EventDays -join ', ')
        Write-Ini $ini 'Events' 'XpEventHours' "$($v.EventFrom)-$($v.EventTo)"
        # Only the server that runs needs the address and the PIN: the other copy is source code people share.
        if ($server -eq $script:servers[0]) { Write-Ini $ini 'Discord' 'WebhookURL' $v.Webhook; Write-Ini $ini 'Studio' 'StudioPin' $v.Pin }
        foreach ($category in $v.Unlocks.Keys) { Write-Ini $ini 'Unlocks' $category ([string]$v.Unlocks[$category]).ToLower() }
        Write-News $server $v.News
    }
}

# --- Modes: named sets of the Combat, Match, Special and Bots pages ---
$modesFile = Join-Path $PSScriptRoot 'My Modes.json'
$modePages = 'Combat', 'Match', 'Special', 'Bots'
$builtIn = [ordered]@{
    'Normal' = @{}
    'Hardcore' = @{ PlayerHealth = '50'; HeadshotDamageMultiplier = '2'; RespawnSeconds = '5' }
    'Chaos' = @{ UnlimitedAbilities = 'true'; EndlessAmmo = 'true'; RespawnSeconds = '0.5'; UltimateChargeMultiplier = '5'; TeamDeathmatchScore = '200' }
    'Sniper Duel' = @{ WeaponSet = 'Snipers'; NoAbilities = 'true'; TeamDeathmatchScore = '30' }
    'Shotgun Brawl' = @{ WeaponSet = 'Shotguns'; PlayerHealth = '200'; RespawnSeconds = '0.5' }
    'Pistols and Aim' = @{ WeaponSet = 'Pistols'; HeadshotDamageMultiplier = '3'; DamageMultiplier = '0.5' }
    'Tank Battle' = @{ PlayerHealth = '500'; DamageMultiplier = '1.5'; EndlessAmmo = 'true' }
    '1v1' = @{ PlayersPerTeam = '1'; TeamDeathmatchScore = '15'; NoAbilities = 'true'; RespawnSeconds = '0.5' }
    'Gun Game' = @{ SpecialMode = 'GunGame'; NoAbilities = 'true'; RespawnSeconds = '0.5' }
    'Juggernaut' = @{ SpecialMode = 'Juggernaut' }
    'Infected' = @{ SpecialMode = 'Infected'; RespawnSeconds = '0.5'; MatchMinutes = '5' }
    'One in the Chamber' = @{ SpecialMode = 'OneInTheChamber'; RespawnSeconds = '0.5'; TeamDeathmatchScore = '50' }
}
$about = @{
    'Normal' = 'The original game'; 'Hardcore' = 'Half health, deadly headshots, slow respawns'; 'Chaos' = 'No cooldowns, endless ammo, first to 200'
    'Sniper Duel' = 'Snipers only, no abilities, first to 30'; 'Shotgun Brawl' = 'Shotguns only with double health'; 'Pistols and Aim' = 'Pistols only, headshots count'
    'Tank Battle' = '500 health and endless ammo'; '1v1' = 'One against one, first to 15'; 'Gun Game' = 'Every kill gives you the next weapon'
    'Juggernaut' = 'One strong soldier, everyone hunts them'; 'Infected' = 'Who dies joins the infected'; 'One in the Chamber' = 'One bullet, and every kill gives another'
}
function Read-Modes {
    $modes = [ordered]@{}
    if (Test-Path -LiteralPath $modesFile) {
        foreach ($mode in ([IO.File]::ReadAllText($modesFile) | ConvertFrom-Json).PSObject.Properties) {
            $values = @{}; foreach ($value in $mode.Value.PSObject.Properties) { $values[$value.Name] = [string]$value.Value }
            $modes[$mode.Name] = $values
        }
    }
    $modes
}
function Write-Modes($modes) { [IO.File]::WriteAllText($modesFile, ($modes | ConvertTo-Json -Depth 5), $utf8) }

# Every setting a mode changes: what it leaves out goes back to normal, except bots and Practice, which then stay as they are.
function Expand-Mode($values) {
    $all = [ordered]@{}
    foreach ($field in $numbers) { if ($modePages -contains $field.Page) { $all[$field.Key] = $(if ($values.Contains($field.Key)) { $values[$field.Key] } else { $field.Default }) } }
    foreach ($list in $lists) { if ($values.Contains($list.Key)) { $all[$list.Key] = $values[$list.Key] } elseif ($list.Section -eq 'Gameplay') { $all[$list.Key] = $list.Default } }
    foreach ($switch in $switches) { $all[$switch.Key] = $(if ($values[$switch.Key] -eq 'true') { 'true' } else { 'false' }) }
    foreach ($key in 'Bots', 'BotNames', 'BotSquad') { if ($values.Contains($key)) { $all[$key] = $values[$key] } }
    $all
}

# --- Schedule: which mode the server plays on which weekday; the server reads it itself (server/config.cjs) ---
$days = [ordered]@{ mon = 'Monday'; tue = 'Tuesday'; wed = 'Wednesday'; thu = 'Thursday'; fri = 'Friday'; sat = 'Saturday'; sun = 'Sunday' }
$scheduleFile = "$($script:servers[0])\schedule.json"
$script:modes = Read-Modes
function Get-ModeValues([string]$name) { if ($builtIn.Contains($name)) { $builtIn[$name] } elseif ($script:modes.Contains($name)) { $script:modes[$name] } }
function Read-Schedule {
    $schedule = [ordered]@{}; $saved = $null
    if (Test-Path -LiteralPath $scheduleFile) { try { $saved = ([IO.File]::ReadAllText($scheduleFile) | ConvertFrom-Json).days } catch { } }
    foreach ($day in $days.Keys) { $name = [string]$saved.$day; $schedule[$day] = $(if ($name -and (Get-ModeValues $name)) { $name } else { '' }) }
    $schedule
}
function Write-Schedule($schedule) {
    $chosen = [ordered]@{}; $used = [ordered]@{}
    foreach ($day in $days.Keys) { if ($schedule[$day]) { $chosen[$day] = $schedule[$day]; $used[$schedule[$day]] = Expand-Mode (Get-ModeValues $schedule[$day]) } }
    if (-not $chosen.Count -and -not (Test-Path -LiteralPath $scheduleFile)) { return }
    [IO.File]::WriteAllText($scheduleFile, ([ordered]@{ days = $chosen; modes = $used } | ConvertTo-Json -Depth 5), $utf8)
}
function Get-TodaysMode { $schedule = Read-Schedule; $schedule[@($days.Keys)[([int][DateTime]::Now.DayOfWeek + 6) % 7]] }

# --- Playlists: what players choose in the game's menu; the launcher edits the same [Playlist ...] sections ---
$script:build = 'season3'
$script:catalog = $null
# The maps and modes of the game, and which of them can be played together (server/proxy/src/match-catalog.cjs).
function Get-Catalog {
    if ($script:catalog) { return $script:catalog }
    $file = @("$repo\output\server\data", "$repo\data" | ForEach-Object { "$_\builds\$($script:build)\matchmaking.json" } | Where-Object { Test-Path -LiteralPath $_ })[0]
    if (-not $file) { throw 'The maps were not found. Run "Build Everything.bat" once.' }
    $data = [IO.File]::ReadAllText($file) | ConvertFrom-Json
    $modes = [ordered]@{}; $maps = [ordered]@{}; $raw = @{}
    foreach ($mode in $data.modes) {
        if (-not $mode.rules -or $data.disabled.modes -contains $mode.key) { continue }
        $raw[$mode.key] = $mode.rules
        $modes[$mode.key] = @{ Name = $mode.name; Base = $(if ($mode.base) { $mode.base } else { $mode.key }); OneLife = [bool]($mode.rules.bomb -or $null -ne $mode.rules.eliminationDraws) }
    }
    foreach ($map in $data.maps) {
        if (-not $map.loading -or $data.disabled.maps -contains $map.key) { continue }
        $fits = @(foreach ($key in $map.modes) {
            $rules = $raw[$key]; $place = $map.loading
            if (-not $rules -or -not $place.spawns.($modes[$key].Base)) { continue }
            if ($rules.attackDefend -and -not $(if ($rules.escort) { $place.escort } else { $place.zoneControl })) { continue }
            if (($rules.capturePoints -and -not $place.domination) -or ($rules.occupy -and -not $place.occupy) -or ($rules.bomb -and -not $place.bomb)) { continue }
            $key
        })
        if ($fits) { $maps[$map.key] = @{ Name = $map.name; Modes = $fits } }
    }
    foreach ($key in @($modes.Keys)) { if (-not @($maps.Values | Where-Object { $_.Modes -contains $key })) { $modes.Remove($key) } }
    $script:catalog = @{ Modes = $modes; Maps = $maps; Playlists = @($data.playlists) }
    $script:catalog
}
function Get-Fitting($modes) { $maps = (Get-Catalog).Maps; @($maps.Keys | Where-Object { $map = $maps[$_]; @($modes | Where-Object { $map.Modes -contains $_ }).Count }) }

function Read-PlaylistSections([string]$server) {
    $found = [ordered]@{}; $current = $null
    foreach ($line in [IO.File]::ReadAllLines("$server\server.ini")) {
        if ($line -match '^\s*\[') { $current = $null; if ($line -match "^\s*\[playlist $($script:build)\.([a-z0-9-]+)\]\s*$") { $current = [ordered]@{}; $found[$Matches[1].ToLower()] = $current } }
        elseif ($null -ne $current -and $line -match '^\s*([^;#=\s][^=]*?)\s*=\s*(.*?)\s*$') { $current[$Matches[1].ToLower()] = $Matches[2] }
    }
    $found
}
# The game's own playlists and yours. `Kept` holds the rules as saved, for a mode of yours that is gone.
function Read-Playlists {
    $catalog = Get-Catalog; $sections = Read-PlaylistSections $script:servers[0]; $own = @{}
    foreach ($list in $catalog.Playlists) { $own[$list.key] = $list }
    $keys = @($catalog.Playlists.key) + @($sections.Keys | Where-Object { -not $own.Contains($_) })
    foreach ($key in $keys) {
        $normal = $own[$key]; $saved = $sections[$key]; if (-not $saved) { $saved = @{} }
        $modes = @($(if ($saved['modes']) { $saved['modes'] -split '\s*,\s*' } else { $normal.modes }))
        $maps = @($(if ($saved['maps']) { $saved['maps'] -split '\s*,\s*' } else { $normal.maps }))
        $fits = Get-Fitting $modes
        if ($normal -and -not $fits) { continue }
        $kept = [ordered]@{}; foreach ($name in @($saved.Keys | Where-Object { $_ -like 'rule.*' })) { $kept[$name] = $saved[$name] }
        [ordered]@{ Key = $key; Preset = [bool]$normal; Id = [string]$(if ($saved['id']) { $saved['id'] } else { $normal.id }); Name = [string]$(if ($saved['name']) { $saved['name'] } else { $normal.name })
            Enabled = $saved['enabled'] -ne 'false'; Mode = [string]$saved['gamemode']; Kept = $kept; Modes = $modes; Maps = $maps
            Screen = [int]$(if ($saved['screen']) { $saved['screen'] } elseif ($normal) { $normal.screen } else { 3 })
            Minimum = [int]$(if ($saved['minimumplayers']) { $saved['minimumplayers'] } elseif ($normal) { $normal.minimumPlayers } else { 2 })
            Maximum = [int]$(if ($saved['maximumplayers']) { $saved['maximumplayers'] } elseif ($normal) { $normal.maximumPlayers } else { 12 }) }
    }
}
# A playlist's mode starts from the original game, so only what differs is written. Bots and Practice stay the server's.
function Get-PlaylistRules($item) {
    $values = Get-ModeValues $item.Mode
    if ($null -eq $values) { return $item.Kept }
    $normal = Expand-Mode @{}; $all = Expand-Mode $values; $rules = [ordered]@{}
    foreach ($key in $all.Keys) { if ($key -notmatch '^(Bots|BotNames|BotSquad|Zombie.*)$' -and $all[$key] -ne $normal[$key]) { $rules["rule.$key"] = $all[$key] } }
    $rules
}
function Write-Playlists([string]$server, $items, $gone = @()) {
    $file = "$server\server.ini"; $text = [IO.File]::ReadAllText($file)
    foreach ($key in @($items | ForEach-Object { $_.Key }) + @($gone)) { $text = [regex]::Replace($text, "(?ims)^[ \t]*\[playlist $($script:build)\.$key\][^\r\n]*.*?(?=^[ \t]*\[|\z)", '') }
    $text = $text.TrimEnd() + "`r`n"
    foreach ($item in $items) {
        $lines = @("[Playlist $($script:build).$($item.Key)]", "id=$($item.Id)", "name=$($item.Name.Trim())", "enabled=$(([string]$item.Enabled).ToLower())", "modes=$($item.Modes -join ',')", "maps=$($item.Maps -join ',')",
            "screen=$($item.Screen)", "minimumplayers=$($item.Minimum)", "maximumplayers=$($item.Maximum)")
        if ($item.Mode) { $lines += "gamemode=$($item.Mode)"; $rules = Get-PlaylistRules $item; foreach ($key in $rules.Keys) { $lines += "$key=$($rules[$key])" } }
        $text += "`r`n" + ($lines -join "`r`n") + "`r`n"
    }
    [IO.File]::WriteAllText($file, $text, $utf8)
}
function Test-Playlists($items) {
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]; $control = "Playlist $($item.Key)"
        if (-not $item.Name.Trim()) { Stop-Save Playlists $control 'Give the playlist a name.' }
        if (-not $item.Modes.Count) { Stop-Save Playlists $control "$($item.Name): choose at least one game mode." }
        if (-not $item.Maps.Count) { Stop-Save Playlists $control "$($item.Name): choose at least one map." }
        foreach ($mode in $item.Modes) {
            $catalog = Get-Catalog
            if ($catalog.Modes.Contains($mode) -and -not @($item.Maps | Where-Object { $catalog.Maps.Contains($_) -and $catalog.Maps[$_].Modes -contains $mode })) { Stop-Save Playlists $control "$($item.Name): choose a map for $($catalog.Modes[$mode].Name) too, or switch that game mode off." }
        }
        if ($item.Minimum -gt $item.Maximum) { Stop-Save Playlists $control "$($item.Name): it cannot start with more players than fit in." }
    }
    if ($items.Count -and -not @($items | Where-Object { $_.Enabled })) { Stop-Save Playlists 'Playlist' 'Switch on at least one playlist, or nobody can play.' }
}
function ConvertTo-Text($value) { ConvertTo-Json $value -Depth 5 -Compress }
# Writes only the playlists that changed since they were read; returns whether any did.
function Save-Playlists($items) {
    $old = @{}; foreach ($item in @(Read-Playlists)) { $old[$item.Key] = ConvertTo-Text $item }
    $changed = @($items | Where-Object { $old[$_.Key] -cne (ConvertTo-Text $_) }); $keys = @($items | ForEach-Object { $_.Key })
    $gone = @($old.Keys | Where-Object { $keys -notcontains $_ })
    if (-not $changed -and -not $gone) { return $false }
    foreach ($item in $changed) { $item.Kept = if ($item.Mode) { $kept = [ordered]@{}; $rules = Get-PlaylistRules $item; foreach ($key in $rules.Keys) { $kept[$key.ToLower()] = $rules[$key] }; $kept } else { [ordered]@{} } }
    foreach ($server in $script:servers) { Write-Playlists $server $changed $gone }
    $true
}
# After a mode of yours changed, its playlists follow.
function Update-PlaylistModes([string]$mode) {
    $items = @(Read-Playlists | Where-Object { $_.Mode -eq $mode })
    if ($items) { foreach ($server in $script:servers) { Write-Playlists $server $items } }
}

# --- Live controls: the game server answers one command per line on this PC only ---
function Send-Live([string]$command, [int]$port = 20099) {
    $client = New-Object Net.Sockets.TcpClient
    try {
        try { $connected = $client.ConnectAsync('127.0.0.1', $port).Wait(1500) } catch { $connected = $false }
        if (-not $connected) { throw 'The server is not running. Start it first.' }
        $client.ReceiveTimeout = 5000
        $stream = $client.GetStream()
        $bytes = $utf8.GetBytes("$command`n")
        $stream.Write($bytes, 0, $bytes.Length)
        $answer = (New-Object IO.StreamReader $stream, $utf8).ReadLine()
    } finally { $client.Dispose() }
    if ($answer -like 'ok *') { return $answer.Substring(3) }
    throw ($answer -replace '^error ', '')
}

# --- Players: the backend answers the same way on its own port ---
function Send-Backend([string]$command) { Send-Live $command 20098 }
function Get-Accounts { foreach ($account in (Send-Backend 'players' | ConvertFrom-Json)) { $account } }

function Get-Players {
    # ConvertFrom-Json gives a JSON array as one object, so it is unrolled here.
    foreach ($session in (Send-Live 'sessions' | ConvertFrom-Json)) {
        [pscustomobject]@{ Id = [string]$session.id; Name = [string]$session.player.name; World = [string]$session.world }
    }
}

# The players a command goes to: those in a match or in Practice, not those in the menu.
function Get-Targets([string]$chosen, [string[]]$worlds) {
    $players = @(Get-Players | Where-Object { $worlds -contains $_.World -and ($chosen -eq 'all' -or $_.Id -eq $chosen) })
    if (-not $players) { throw "No player is in a $($worlds[0]) right now." }
    $players
}

function Invoke-Live([string]$chosen, [string]$verb, [string]$arguments = '', [string[]]$worlds = @('match', 'practice'), [switch]$Once) {
    $players = @(Get-Targets $chosen $worlds)
    # Commands about the whole match need only one of its players.
    if ($Once) { $players = @($players[0]) }
    $done = @(); $failed = @()
    foreach ($player in $players) {
        try { [void](Send-Live "$verb $($player.Id) $arguments".Trim()); $done += $player.Name } catch { $failed += "$($player.Name): $($_.Exception.Message)" }
    }
    if ($failed) { throw ($failed -join "`n") }
    if ($Once) { 'the match' } else { $done -join ', ' }
}

# --- The window: its look is in Tools\easy-settings.xaml, its pages are built here ---
$window = [Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText("$PSScriptRoot\Tools\easy-settings.xaml"))
foreach ($part in 'NavList', 'Light', 'LightText', 'Discard', 'Save', 'SaveButtons', 'Message', 'Reset', 'PageTitle', 'PageAbout', 'Scroller') { Set-Variable "ui$part" $window.FindName($part) }
$pages = [ordered]@{}; $cards = @{}; $controls = @{}

function New-Text([string]$text, [string]$style = 'Label') { New-Object Windows.Controls.TextBlock -Property @{ Text = $text; Style = $window.FindResource($style) } }
function Add-Group([string]$text) { [void]$uiNavList.Children.Add((New-Text $text 'Group')) }
# Live pages work at once: they have nothing to save.
function Add-Page([string]$key, [string]$title, [int]$icon, [string]$about, [switch]$Live, [switch]$Reset) {
    $panel = New-Object Windows.Controls.StackPanel -Property @{ HorizontalAlignment = 'Left' }
    $nav = New-Object Windows.Controls.RadioButton -Property @{ Content = $title; Tag = [string][char]$icon; Style = $window.FindResource('Nav'); GroupName = 'Pages' }
    $pages[$key] = @{ Title = $title; About = $about; Panel = $panel; Nav = $nav; Live = [bool]$Live; Reset = [bool]$Reset }
    $nav.Add_Checked({ param($sender) foreach ($key in $pages.Keys) { if ($pages[$key].Nav -eq $sender) { Show-Page $key } } })
    [void]$uiNavList.Children.Add($nav)
}
function Get-Card([string]$page, [string]$title) {
    if (-not $cards["$page/$title"]) {
        $stack = New-Object Windows.Controls.StackPanel
        if ($title) { [void]$stack.Children.Add((New-Text $title 'CardTitle')) }
        [void]$pages[$page].Panel.Children.Add((New-Object Windows.Controls.Border -Property @{ Style = $window.FindResource('CardBox'); Child = $stack }))
        $cards["$page/$title"] = $stack
    }
    $cards["$page/$title"]
}
function Add-Hint($card, [string]$text, [string]$margin = '0,0,0,10') { $hint = New-Text $text 'Hint'; $hint.Margin = $margin; [void]$card.Children.Add($hint); $hint }
# One setting: its name and a hint on the left, the control on the right.
function Add-Row($card, [string]$label, [string]$hint, $control) {
    $grid = New-Object Windows.Controls.Grid -Property @{ Margin = '0,6'; MinHeight = 36 }
    foreach ($width in '*', 'Auto') { $grid.ColumnDefinitions.Add((New-Object Windows.Controls.ColumnDefinition -Property @{ Width = $width })) }
    $texts = New-Object Windows.Controls.StackPanel -Property @{ VerticalAlignment = 'Center'; Margin = '0,0,16,0' }
    [void]$texts.Children.Add((New-Text $label))
    $hintText = New-Text $hint 'Hint'; if (-not $hint) { $hintText.Visibility = 'Collapsed' }
    [void]$texts.Children.Add($hintText)
    [Windows.Controls.Grid]::SetColumn($control, 1); $control.VerticalAlignment = 'Center'
    $target = if ($control -is [Windows.Controls.Panel]) { $control.Children[$control.Children.Count - 1] } else { $control }
    [Windows.Automation.AutomationProperties]::SetName($target, $label); [Windows.Automation.AutomationProperties]::SetHelpText($target, $hint)
    [void]$grid.Children.Add($texts); [void]$grid.Children.Add($control); [void]$card.Children.Add($grid)
    $hintText
}
function New-Box([string]$text = '', [double]$width = 320) { New-Object Windows.Controls.TextBox -Property @{ Text = $text; Width = $width } }
function New-List($items, [double]$width = 220) {
    $list = New-Object Windows.Controls.ComboBox -Property @{ Width = $width }
    foreach ($item in $items) { [void]$list.Items.Add([string]$item) }
    $list
}
function New-Switch([bool]$on, [string]$text = '') { New-Object Windows.Controls.CheckBox -Property @{ IsChecked = $on; Content = $text } }
function New-Row([string]$margin = '0') { New-Object Windows.Controls.WrapPanel -Property @{ Margin = $margin } }
function Show-Message([string]$text, [string]$color = 'Text') { $uiMessage.Text = $text; $uiMessage.Foreground = $window.FindResource($color) }
# A button; the text its action returns is the good news, an error the bad.
function New-Action([string]$text, [scriptblock]$action, [string]$style = '') {
    $button = New-Object Windows.Controls.Button -Property @{ Content = $text; Tag = $action }
    if ($style) { $button.Style = $window.FindResource($style) }
    $button.Add_Click({
        param($sender)
        try { $answer = & $sender.Tag; if ($answer) { Show-Message "$answer" 'Good' } } catch { Show-Failure $_ }
    })
    $button
}
function Add-Actions($card, $buttons, [string]$margin = '0,8,0,-8') { $row = New-Row $margin; foreach ($button in $buttons) { [void]$row.Children.Add($button) }; [void]$card.Children.Add($row) }
function Confirm-Action([string]$question, [string]$title) { [Windows.MessageBox]::Show($window, $question, $title, 'YesNo', 'Warning') -eq 'Yes' }

# Pages keep one width, with or without a scroll bar.
function Update-Width { if ($uiScroller.Content -and $uiScroller.ActualWidth -gt 100) { $uiScroller.Content.Width = [math]::Min(780, $uiScroller.ActualWidth - 66) } }
$uiScroller.Add_SizeChanged({ Update-Width })

function Show-Page([string]$key) {
    $page = $pages[$key]; $script:page = $key
    $uiPageTitle.Text = $page.Title; $uiPageAbout.Text = $page.About
    $uiScroller.Content = $page.Panel; Update-Width; $uiScroller.ScrollToTop()
    $uiReset.Visibility = if ($page.Reset) { 'Visible' } else { 'Collapsed' }
    if (-not $page.Nav.IsChecked) { $page.Nav.IsChecked = $true }
    Show-Message ''
    if ($page.Live) { try { if ($key -eq 'Players') { Show-Message (Update-Accounts) 'Good' } else { Show-Message (Update-Players) 'Good' } } catch { Show-Failure $_ } }
    if ($key -eq 'Home') { Update-Home }
    Update-Dirty
}
# Says what is wrong; a setting that cannot be saved is opened and gets the keyboard.
function Show-Failure($problem) {
    $where = $script:failed; $script:failed = $null
    if ($where) {
        $pages[$where.Page].Nav.IsChecked = $true
        if ($where.Control -match '^News (\d)$') { $newsPick.SelectedIndex = [int]$Matches[1] }
        elseif ($where.Control -match '^Playlist (custom-\S+)$') { Update-PlaylistList $Matches[1] }
        elseif ($controls[$where.Control]) { $controls[$where.Control].BringIntoView(); [void]$controls[$where.Control].Focus() }
    }
    Show-Message $problem.Exception.Message 'Bad'
}

Add-Page Home 'Home' 0xE80F 'What your server is doing, and where to start.'
Add-Group 'Game'
Add-Page Modes 'Modes' 0xE7FC 'Pick how your server plays. A mode fills in Combat, Match, Special rules and Bots.'
Add-Page Playlists 'Playlists' 0xE8FD "What players choose in the game's menu. A playlist can have a mode of its own, so only that one plays it."
Add-Page Schedule 'Schedule' 0xE787 'Let the server change by itself: a mode for each day, and hours with bonus XP.'
Add-Page Combat 'Combat' 0xE945 'Damage, health, respawns and abilities.' -Reset
Add-Page Match 'Match' 0xE916 'How long a match lasts and what wins it.' -Reset
Add-Page Special 'Special rules' 0xE734 'Gun Game, Juggernaut, Infected, One in the Chamber, weapon limits and zombies.' -Reset
Add-Page Bots 'Bots' 0xE99A 'How good they are, what they are called, and bots of your own.' -Reset
Add-Group 'Create'
Add-Page Studio 'Scripts and maps' 0xE70F 'Make your own rules and maps, watch matches live, and put your own text on the screen.'
Add-Group 'Rewards'
Add-Page XP 'XP' 0xE74A 'How fast everyone levels up.' -Reset
Add-Page Challenges 'Daily challenges' 0xE73E "Three challenges a day, shown in the game's own menu. New ones come at $(([DateTime]::UtcNow.Date.AddHours(9)).ToLocalTime().ToString('HH:mm'))." -Reset
Add-Page Unlocks 'Unlocks' 0xE785 'What everybody has from the start. Everything else is earned.' -Reset
Add-Group 'Server'
Add-Page News 'News' 0xE789 "Up to $($script:newsSlots) items in the game's menu, each with its own picture. The first one comes first there too."
Add-Page Discord 'Discord' 0xE8BD 'Tell your Discord channel when the server starts and how matches end.'
Add-Page Maps 'Maps and stats' 0xE707 'These open in your browser. Only this PC can see them.'
Add-Group 'Right now'
Add-Page Players 'Players' 0xE716 'Everybody with an account here. Works at once, while the server is running.' -Live
Add-Page Live 'Live match' 0xE768 'Change the match that is being played. Works at once; nothing here is saved.' -Live

# Home
$card = Get-Card Home 'Server'
$homeState = New-Text ''; $homeState.FontSize = 16; [void]$card.Children.Add($homeState)
$homeNote = Add-Hint $card '' '0,4,0,6'
$startButton = New-Action 'Start the server' {
    if (-not (Test-Path -LiteralPath "$repo\output\server\BattleCatPanel.exe")) { throw 'The server is not built yet. Run "Build Everything.bat" first.' }
    Start-Process "$repo\output\server\BattleCatPanel.exe" -WorkingDirectory "$repo\output\server"; 'The server panel is opening. Press Start there.'
} 'Primary'
Add-Actions $card @($startButton, (New-Action 'Player stats' { Open-Studio 'stats' }), (New-Action 'Watch live' { Open-Creator 'live' }), (New-Action 'Match history' { Open-Studio 'matches' }))
$card = Get-Card Home 'Name'
$controls.Name = New-Box (Read-Ini 'Name') 320
[void](Add-Row $card 'Server name' 'What players see' $controls.Name)
$card = Get-Card Home 'Now set'
$homeList = Add-Hint $card '' '0'; $homeList.FontSize = 14; $homeList.LineHeight = 24
$card = Get-Card Home 'Quick start'
Add-Actions $card @((New-Action 'Write a script' { Open-Creator 'scripts' }), (New-Action 'Create a map' { Open-Creator 'maps' }), (New-Action 'Make a playlist' { $pages.Playlists.Nav.IsChecked = $true }), (New-Action 'Choose a mode' { $pages.Modes.Nav.IsChecked = $true }), (New-Action 'Plan the week' { $pages.Schedule.Nav.IsChecked = $true }), (New-Action 'Write news' { $pages.News.Nav.IsChecked = $true }), (New-Action 'Set daily challenges' { $pages.Challenges.Nav.IsChecked = $true })) '0,0,0,-8'

# Settings with lists, numbers and switches build themselves from the tables above.
$bots = New-List @('Off', 'Weak', 'Medium', 'Strong', 'Random'); $controls.Bots = $bots
[void](Add-Row (Get-Card Bots 'How good they are') 'Difficulty' 'Random = a mix' $bots)
$hints = @{}
foreach ($list in $lists) {
    $controls[$list.Key] = New-List $list.Items.Values
    $hints[$list.Key] = Add-Row (Get-Card $list.Page $list.Card) $list.Label $list.Hint $controls[$list.Key]
}
foreach ($field in $numbers) {
    $row = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
    $back = New-Object Windows.Controls.Button -Property @{ Content = 'Back to normal'; Style = $window.FindResource('Undo'); Visibility = 'Hidden'; Tag = $field; Focusable = $false }
    $back.Add_Click({ param($sender) $controls[$sender.Tag.Key].Text = $sender.Tag.Default })
    $box = New-Box '' 96; $box.TextAlignment = 'Center'; $box.Tag = @{ Field = $field; Back = $back }
    # Marks a value that differs from normal, and one that cannot be saved.
    $box.Add_TextChanged({
        param($sender)
        $field = $sender.Tag.Field; $text = $sender.Text.Trim()
        $sender.Tag.Back.Visibility = if ($text -eq $field.Default) { 'Hidden' } else { 'Visible' }
        try { Test-Number $field $text; $sender.BorderBrush = $window.FindResource('InputLine'); $sender.ToolTip = $null }
        catch { $sender.BorderBrush = $window.FindResource('Bad'); $sender.ToolTip = $_.Exception.Message }
        $script:failed = $null
    })
    [void]$row.Children.Add($back); [void]$row.Children.Add($box); $controls[$field.Key] = $box
    if ($field.Key -ne 'XpEventMultiplier') { $hints[$field.Key] = Add-Row (Get-Card $field.Page $field.Card) $field.Label $field.Hint $row } else { $eventRow = $row }
}
foreach ($switch in $switches) {
    $controls[$switch.Key] = New-Switch $false
    [void](Add-Row (Get-Card $switch.Page $switch.Card) $switch.Label $switch.Hint $controls[$switch.Key])
}
$card = Get-Card Special 'What the special modes do'
[void](Add-Hint $card 'Gun Game: every kill gives you the next weapon. Finish all 14 to win.' '0,0,0,6')
[void](Add-Hint $card 'Juggernaut: the first kill makes a strong soldier the other team can see through walls. Kill them to take over.' '0,0,0,6')
[void](Add-Hint $card 'Infected: who dies joins the infected, and the score counts survivors. Only in Team Deathmatch.' '0,0,0,6')
[void](Add-Hint $card 'One in the Chamber: a pistol with one bullet that kills with one hit. Every kill gives you another; if you miss, use your knife or wait ten seconds.' '0')
$card = Get-Card Bots 'Names'
[void](Add-Hint $card 'One name on each line, or with commas between. The game puts [BOT] in front. Leave it empty for the usual names.')
$controls.BotNames = New-Box '' ([double]::NaN); $controls.BotNames.AcceptsReturn = $true; $controls.BotNames.Height = 120; $controls.BotNames.TextWrapping = 'Wrap'; $controls.BotNames.VerticalScrollBarVisibility = 'Auto'
[Windows.Automation.AutomationProperties]::SetName($controls.BotNames, 'Bot names'); [void]$card.Children.Add($controls.BotNames)

# Bots of your own; $controls.BotSquad is only the text they are saved as.
$card = Get-Card Bots 'Your own bots'
[void](Add-Hint $card 'Up to 12. They join first, always under their name, and play the way you choose. A Bodyguard stays close to a player on its team.')
$controls.BotSquad = New-Box ''; $squadRows = New-Object Windows.Controls.StackPanel; [void]$card.Children.Add($squadRows)
$script:fillingSquad = $false
function Update-Squad {
    if ($script:fillingSquad) { return }
    $controls.BotSquad.Text = @(foreach ($row in $squadRows.Children) {
        $name, $style, $skill, $side = $row.Tag
        "$(($name.Text -replace '[,:;#\r\n]+\s*', ' ').Trim()):$(@($squadStyles.Keys)[$style.SelectedIndex]):$(@($squadSkills.Keys)[$skill.SelectedIndex]):$(@($squadSides.Keys)[$side.SelectedIndex])"
    }) -join ', '
    $squadAdd.IsEnabled = $squadRows.Children.Count -lt 12
}
function Add-SquadBot([string]$text) {
    $parts = @($text -split ':' | ForEach-Object { $_.Trim() }) + @('', '', '', '')
    $row = New-Row '0,0,0,8'; $name = New-Box $parts[0] 190; $name.MaxLength = 24
    $style = New-List $squadStyles.Values 128; $skill = New-List $squadSkills.Values 112; $side = New-List $squadSides.Values 124
    foreach ($pair in @(@($style, $squadStyles, $parts[1], 'Style'), @($skill, $squadSkills, $parts[2], 'Skill'), @($side, $squadSides, $parts[3], 'Team'))) {
        $pair[0].SelectedIndex = [math]::Max(0, [array]::IndexOf(@($pair[1].Keys | ForEach-Object { $_.ToLower() }), $pair[2].ToLower()))
        [Windows.Automation.AutomationProperties]::SetName($pair[0], $pair[3]); $pair[0].Add_SelectionChanged({ Update-Squad })
    }
    [Windows.Automation.AutomationProperties]::SetName($name, 'Name of your bot'); $name.Add_TextChanged({ Update-Squad })
    $gone = New-Action 'Remove' {}; $gone.MinWidth = 0; $gone.Tag = [scriptblock]::Create(''); $gone.Add_Click({ param($sender) $squadRows.Children.Remove($sender.Parent); Update-Squad; Update-Dirty })
    foreach ($part in $name, $style, $skill, $side) { $part.Margin = '0,0,8,0'; [void]$row.Children.Add($part) }
    $gone.Margin = '0'; [void]$row.Children.Add($gone); $row.Tag = @($name, $style, $skill, $side); [void]$squadRows.Children.Add($row)
}
function Set-Squad([string]$text) {
    $script:fillingSquad = $true; $squadRows.Children.Clear()
    foreach ($bot in @($text -split ',' | Where-Object { $_.Trim() })) { Add-SquadBot $bot }
    $script:fillingSquad = $false; Update-Squad
}
$squadAdd = New-Action 'Add a bot' { Add-SquadBot ''; Update-Squad; [void]$squadRows.Children[$squadRows.Children.Count - 1].Tag[0].Focus() }
Add-Actions $card @($squadAdd) '0,4,0,-8'

# Daily challenges: a random one has the game's own number.
function Update-Challenges {
    foreach ($level in $difficulties.Keys) {
        $kind = Get-Choice "Daily$level"; $target = $controls["Daily${level}Target"]
        $target.IsEnabled = $kind -ne 'Random'
        $hint = $hints["Daily${level}Target"]; $hint.Visibility = 'Visible'
        $hint.Text = if ($kind -eq 'Random') { 'The game decides for a random challenge' } else { "Normal = $($dailies[$kind][1 + @($difficulties.Keys).IndexOf($level)])" }
    }
}
$card = Get-Card Challenges 'Good to know'
[void](Add-Hint $card 'A challenge you change starts again for everyone, unless they finished it today. The menu in the game may still show the usual reward; players get the bonus XP you set here.' '0')

# Unlocks
$card = Get-Card Unlocks 'Unlocked for everyone'
$grid = New-Object Windows.Controls.Primitives.UniformGrid -Property @{ Columns = 2 }
foreach ($category in $categories) {
    $controls["Unlock$category"] = New-Switch $false ($category -creplace '(?<=[a-z])(?=[A-Z])', ' '); $controls["Unlock$category"].Margin = '0,8'
    [void]$grid.Children.Add($controls["Unlock$category"])
}
[void]$card.Children.Add($grid)

# Modes
$card = Get-Card Modes ''
$modeNote = Add-Hint $card '' '0,0,0,12'
$modeList = New-Object Windows.Controls.ListBox -Property @{ Tag = [double]194 }; [Windows.Automation.AutomationProperties]::SetName($modeList, 'Modes'); [void]$card.Children.Add($modeList)
function Update-Modes([string]$chosen = 'Normal') {
    $modeList.Items.Clear()
    foreach ($mode in $builtIn.Keys) { [void]$modeList.Items.Add([pscustomobject]@{ Name = $mode; About = $about[$mode]; Own = $false }) }
    foreach ($mode in $script:modes.Keys) { [void]$modeList.Items.Add([pscustomobject]@{ Name = $mode; About = 'Your own mode'; Own = $true }) }
    $modeList.SelectedItem = $modeList.Items | Where-Object { $_.Name -eq $chosen } | Select-Object -First 1
    # The schedule offers the same modes; a deleted one leaves its days.
    foreach ($day in $days.Keys) {
        $list = $controls["Day$day"]; $before = [string]$list.SelectedItem
        $list.Items.Clear(); [void]$list.Items.Add($noMode)
        foreach ($item in $modeList.Items) { [void]$list.Items.Add($item.Name) }
        $list.SelectedItem = if ($list.Items.Contains($before)) { $before } else { $noMode }
    }
}
function Get-Mode { if (-not $modeList.SelectedItem) { throw 'Choose a mode first.' }; $modeList.SelectedItem }
function Use-Mode($values) { $all = Expand-Mode $values; foreach ($key in $all.Keys) { Set-Control $key $all[$key] } }
function Read-Window {
    $values = [ordered]@{ Bots = [string]$bots.SelectedItem; BotNames = Get-BotNames $controls.BotNames.Text; BotSquad = $controls.BotSquad.Text }
    foreach ($field in $numbers) { if ($modePages -contains $field.Page) { Test-Number $field $controls[$field.Key].Text.Trim(); $values[$field.Key] = $controls[$field.Key].Text.Trim() } }
    foreach ($list in $lists) { if ($modePages -contains $list.Page) { $values[$list.Key] = Get-Choice $list.Key } }
    foreach ($switch in $switches) { $values[$switch.Key] = ([string]$controls[$switch.Key].IsChecked).ToLower() }
    $values
}
Add-Actions $card @(
    (New-Action 'Use this mode' { $mode = Get-Mode; Use-Mode (Get-ModeValues $mode.Name); "$($mode.Name): $(Save-Window)" } 'Primary')
    (New-Action 'Fill in only' { $mode = Get-Mode; Use-Mode (Get-ModeValues $mode.Name); "$($mode.Name) is filled in. Change what you like on the other pages, then press Save." })
    (New-Action 'Delete' {
        $mode = Get-Mode
        if (-not $mode.Own) { throw 'The built-in modes cannot be deleted.' }
        if (Confirm-Action "Delete the mode $($mode.Name)?" 'Delete') {
            $script:modes.Remove($mode.Name); Write-Modes $script:modes; Update-Modes; Write-Schedule (Read-Schedule); Update-PlaylistItem; Update-PlaylistModeList; if ($script:playlistShown) { Show-Playlist $script:playlistShown }; "$($mode.Name) is deleted."
        }
    } 'Danger')
) '0,6,0,-8'
$card = Get-Card Modes 'Make your own'
[void](Add-Hint $card 'Set up Combat, Match, Special rules and Bots the way you like, then keep it here under a name.')
$modeName = New-Box '' 260; $modeName.MaxLength = 40; $modeName.Margin = '0,0,8,8'; [Windows.Automation.AutomationProperties]::SetName($modeName, 'Name of your mode')
Add-Actions $card @($modeName, (New-Action 'Save as my mode' {
    $new = $modeName.Text.Trim()
    if (-not $new) { throw 'Type a name for your mode first.' }
    if ($builtIn.Contains($new)) { throw "$new is a built-in mode. Choose another name." }
    $script:modes[$new] = Read-Window; Write-Modes $script:modes; Update-Modes $new; Write-Schedule (Read-Schedule); Update-PlaylistModes $new; Update-PlaylistItem; Update-PlaylistModeList; if ($script:playlistShown) { Show-Playlist $script:playlistShown }; $modeName.Text = ''; "$new is in your list. You can also use it on the Schedule and Playlists pages."
})) '0,0,0,-8'

# Playlists: one of yours at a time; $script:playlists holds all of them.
$card = Get-Card Playlists 'Your playlists'
$playlistNone = Add-Hint $card 'You have none yet. Press New playlist to make one, for example with only Gun Game.'
$playlistPick = New-Object Windows.Controls.ListBox -Property @{ Tag = [double]194 }; [Windows.Automation.AutomationProperties]::SetName($playlistPick, 'Your playlists'); [void]$card.Children.Add($playlistPick)
$script:playlists = @(); $script:playlistShown = $null; $script:playlistsRead = $false
$playlistDelete = New-Action 'Delete' {
    $item = $script:playlistShown; if (-not $item) { throw 'Choose a playlist first.' }
    if (Confirm-Action "Delete the playlist $($item.Name)?" 'Delete') {
        $script:playlists = @($script:playlists | Where-Object { $_.Key -ne $item.Key }); $script:playlistShown = $null; Update-PlaylistList; Update-Dirty; "$($item.Name) is taken off the list. Press Save to keep that."
    }
} 'Danger'
Add-Actions $card @((New-Action 'New playlist' {
    $used = @($script:playlists | ForEach-Object { $_.Key }); $number = 1; while ($used -contains "custom-$number") { $number++ }
    if ($script:playlists.Count -ge 60) { throw 'There is no room for more playlists. Delete one first.' }
    Update-PlaylistItem
    $id = [guid]::NewGuid().ToString('N').ToUpper()
    $script:playlists += [ordered]@{ Key = "custom-$number"; Preset = $false; Id = $id; Name = $newPlaylist; Enabled = $true; Mode = ''; Kept = [ordered]@{}; Modes = @('tdm'); Maps = @(Get-Fitting 'tdm'); Screen = 3; Minimum = 2; Maximum = 12 }
    Update-PlaylistList "custom-$number"; [void]$playlistMode.Focus(); Update-Dirty; 'Choose what it plays, then press Save.'
} 'Primary'), $playlistDelete) '0,0,0,-8'
$newPlaylist = 'New playlist'; $serverMode = 'Same as the server'
$card = Get-Card Playlists 'This playlist'; $playlistCards = @($card.Parent)
$playlistOn = New-Switch $false; [void](Add-Row $card 'Show it in the game' 'Off keeps it for later' $playlistOn)
$playlistMode = New-List @($serverMode); $playlistModeHint = Add-Row $card 'Mode' ' ' $playlistMode
$playlistName = New-Box '' 320; $playlistName.MaxLength = 60; [void](Add-Row $card 'Name' 'What players see in the menu' $playlistName)
$playlistMaximum = New-List @(2, 4, 6, 8, 10, 12) 96; [void](Add-Row $card 'Players in a match' 'Both teams together, bots included' $playlistMaximum)
$playlistMinimum = New-List (2..12) 96; [void](Add-Row $card 'Players to start' 'Only counts when bots are off' $playlistMinimum)
$card = Get-Card Playlists 'Game modes'; $playlistCards += $card.Parent
$playlistModesHint = Add-Hint $card ' '
$playlistModes = New-Object Windows.Controls.Primitives.UniformGrid -Property @{ Columns = 3 }; [void]$card.Children.Add($playlistModes)
$card = Get-Card Playlists 'Maps'; $playlistCards += $card.Parent
$playlistMapsHint = Add-Hint $card ' '
function Set-Maps([bool]$on) { $script:fillingPlaylist = $true; foreach ($box in $playlistMaps.Children) { $box.IsChecked = $on -and $box.IsEnabled }; $script:fillingPlaylist = $false; Update-PlaylistItem; Update-Dirty }
$playlistMaps = New-Object Windows.Controls.Primitives.UniformGrid -Property @{ Columns = 3 }
Add-Actions $card @((New-Action 'All maps' { Set-Maps $true }), (New-Action 'No maps' { Set-Maps $false })) '0,0,0,4'; [void]$card.Children.Add($playlistMaps)
$card = Get-Card Playlists "The game's own playlists"
[void](Add-Hint $card 'Switch off what players should not see. To change their maps, use the Playlists page of the server panel.')
$presetGrid = New-Object Windows.Controls.Primitives.UniformGrid -Property @{ Columns = 2 }
function Set-Presets([bool]$on) { foreach ($box in $presetGrid.Children) { $box.IsChecked = $on }; Update-Dirty }
Add-Actions $card @((New-Action 'All on' { Set-Presets $true }), (New-Action 'All off' { Set-Presets $false })) '0,0,0,4'; [void]$card.Children.Add($presetGrid)

function Get-PlaylistSpecial([string]$mode) { $values = Get-ModeValues $mode; if ($values -and $values['SpecialMode']) { $values['SpecialMode'] } else { 'Off' } }
function Test-ModeFits([string]$key, [string]$special) {
    $mode = (Get-Catalog).Modes[$key]
    if ($special -eq 'Infected') { $mode.Base -eq 'tdm' } elseif ($special -ne 'Off') { -not $mode.OneLife } else { $true }
}
# Builds the switches once, when the playlists are first needed: reading the game's maps takes a moment.
function Initialize-Playlists {
    $catalog = Get-Catalog
    if (-not $playlistModes.Children.Count) {
        foreach ($key in $catalog.Modes.Keys) { $box = New-Switch $false $catalog.Modes[$key].Name; $box.Tag = $key; $box.Margin = '0,6'; $box.Add_Click({ Update-PlaylistChoices }); [void]$playlistModes.Children.Add($box) }
        foreach ($key in $catalog.Maps.Keys) { $box = New-Switch $false $catalog.Maps[$key].Name; $box.Tag = $key; $box.Margin = '0,6'; $box.Add_Click({ Update-PlaylistItem }); [void]$playlistMaps.Children.Add($box) }
    }
    $script:playlists = @(Read-Playlists); $script:playlistsRead = $true
    $presetGrid.Children.Clear()
    foreach ($item in $script:playlists) { if ($item.Preset) { $box = New-Switch $item.Enabled $item.Name; $box.Tag = $item; $box.Margin = '0,6'; [void]$presetGrid.Children.Add($box) } }
    $key = if ($script:playlistShown) { $script:playlistShown.Key }; $script:playlistShown = $null
    Update-PlaylistModeList; Update-PlaylistList $key
}
function Update-PlaylistModeList {
    $script:fillingPlaylist = $true; $before = [string]$playlistMode.SelectedItem
    $playlistMode.Items.Clear(); [void]$playlistMode.Items.Add($serverMode)
    $kept = @($script:playlists | Where-Object { $_.Mode } | ForEach-Object { $_.Mode })
    foreach ($name in @($builtIn.Keys) + @($script:modes.Keys) + $kept) { if (-not $playlistMode.Items.Contains($name)) { [void]$playlistMode.Items.Add($name) } }
    $playlistMode.SelectedItem = $(if ($playlistMode.Items.Contains($before)) { $before } else { $serverMode }); $script:fillingPlaylist = $false
}
# From the controls to the item.
function Update-PlaylistItem {
    foreach ($box in $presetGrid.Children) { $box.Tag.Enabled = [bool]$box.IsChecked }
    $item = $script:playlistShown; if (-not $item -or $script:fillingPlaylist) { return }
    $item.Name = $playlistName.Text; $item.Enabled = [bool]$playlistOn.IsChecked; $item.Mode = $(if ($playlistMode.SelectedIndex -gt 0) { [string]$playlistMode.SelectedItem } else { '' })
    $item.Maximum = [int]$playlistMaximum.SelectedItem; $item.Minimum = [int]$playlistMinimum.SelectedItem
    $modes = @($playlistModes.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag }); $maps = @($playlistMaps.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
    # The same choice in another order is no change.
    if (Compare-Object @($item.Modes) $modes) { $item.Modes = $modes }
    if (Compare-Object @($item.Maps) $maps) { $item.Maps = $maps }
    $playlistMapsHint.Text = "$($maps.Count) of $(@($playlistMaps.Children | Where-Object { $_.IsEnabled }).Count) that fit these game modes. Players vote between a few of them."
}
# What the chosen mode can be played with, and the maps for it.
function Update-PlaylistChoices {
    if ($script:fillingPlaylist -or -not $script:playlistShown) { return }
    $script:fillingPlaylist = $true
    $name = [string]$playlistMode.SelectedItem; $special = Get-PlaylistSpecial $name
    foreach ($box in $playlistModes.Children) { $box.IsEnabled = Test-ModeFits $box.Tag $special; if (-not $box.IsEnabled) { $box.IsChecked = $false } }
    if (-not @($playlistModes.Children | Where-Object { $_.IsChecked })) { foreach ($box in $playlistModes.Children) { if ($box.Tag -eq 'tdm') { $box.IsChecked = $true } } }
    $all = -not @($playlistMaps.Children | Where-Object { $_.IsEnabled -and -not $_.IsChecked })
    $fits = Get-Fitting @($playlistModes.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
    foreach ($box in $playlistMaps.Children) { $box.IsEnabled = $fits -contains $box.Tag; $box.IsChecked = $box.IsEnabled -and ($all -or $box.IsChecked) }
    if (-not @($playlistMaps.Children | Where-Object { $_.IsChecked })) { foreach ($box in $playlistMaps.Children) { $box.IsChecked = $box.IsEnabled } }
    Update-PlaylistHints; $script:fillingPlaylist = $false; Update-PlaylistItem
}
function Update-PlaylistHints {
    $name = [string]$playlistMode.SelectedItem; $special = Get-PlaylistSpecial $name
    $playlistModeHint.Text = if ($name -eq $serverMode) { 'Follows your settings and your schedule' } elseif ($about[$name]) { $about[$name] } elseif ($null -ne (Get-ModeValues $name)) { 'Your own mode' } else { 'As it was when you saved it' }
    $playlistModesHint.Text = if ($special -eq 'Infected') { 'Infected is played on Team Deathmatch.' } elseif ($special -ne 'Off') { "$name is played on top of one of these. Team Deathmatch suits it best." } else { 'With more than one, players vote.' }
}
function Show-Playlist($item) {
    $script:playlistShown = $item
    foreach ($part in $playlistCards) { $part.Visibility = if ($item) { 'Visible' } else { 'Collapsed' } }
    $playlistDelete.IsEnabled = [bool]$item
    if (-not $item) { return }
    $script:fillingPlaylist = $true
    $playlistName.Text = $item.Name; $playlistOn.IsChecked = $item.Enabled; $playlistMode.SelectedItem = $(if ($item.Mode) { $item.Mode } else { $serverMode })
    $playlistMaximum.SelectedItem = [string]$item.Maximum; $playlistMinimum.SelectedItem = [string]$item.Minimum
    $special = Get-PlaylistSpecial $item.Mode; $fits = Get-Fitting $item.Modes
    foreach ($box in $playlistModes.Children) { $box.IsEnabled = Test-ModeFits $box.Tag $special; $box.IsChecked = $item.Modes -contains $box.Tag }
    foreach ($box in $playlistMaps.Children) { $box.IsEnabled = $fits -contains $box.Tag; $box.IsChecked = $box.IsEnabled -and $item.Maps -contains $box.Tag }
    Update-PlaylistHints; $script:fillingPlaylist = $false
    # Maps that cannot be played any more are left out without counting as a change.
    $item.Maps = @($item.Maps | Where-Object { $fits -contains $_ }); Update-PlaylistItem
}
function Update-PlaylistList([string]$chosen = '') {
    $own = @($script:playlists | Where-Object { -not $_.Preset })
    if (-not $chosen -and $script:playlistShown) { $chosen = $script:playlistShown.Key }
    $script:fillingList = $true; $playlistPick.Items.Clear()
    foreach ($item in $own) {
        $plays = if ($item.Mode) { $item.Mode } else { 'Server settings' }
        [void]$playlistPick.Items.Add([pscustomobject]@{ Name = $item.Name; About = "$plays, $(if ($item.Enabled) { "$($item.Maps.Count) map$(if ($item.Maps.Count -ne 1) { 's' })" } else { 'off' })"; Key = $item.Key })
    }
    $pick = $playlistPick.Items | Where-Object { $_.Key -eq $chosen } | Select-Object -First 1
    $playlistPick.SelectedItem = $(if ($pick) { $pick } elseif ($playlistPick.Items.Count) { $playlistPick.Items[0] }); $script:fillingList = $false
    $playlistNone.Visibility = if ($own) { 'Collapsed' } else { 'Visible' }
    $item = if ($playlistPick.SelectedItem) { $own | Where-Object { $_.Key -eq $playlistPick.SelectedItem.Key } }
    if (-not $item -or -not $script:playlistShown -or $script:playlistShown.Key -ne $item.Key) { Show-Playlist $item }
    $script:playlistTexts = Get-PlaylistTexts
}
function Get-PlaylistTexts { @($script:playlists | Where-Object { -not $_.Preset } | ForEach-Object { "$($_.Key)|$($_.Name)|$($_.Mode)|$($_.Enabled)|$($_.Maps.Count)" }) -join '/' }
$playlistPick.Add_SelectionChanged({
    param($sender, $e) $e.Handled = $true
    if ($script:fillingList -or -not $playlistPick.SelectedItem) { return }
    Update-PlaylistItem; $key = $playlistPick.SelectedItem.Key; Show-Playlist ($script:playlists | Where-Object { $_.Key -eq $key })
})
$playlistMode.Add_SelectionChanged({
    if ($script:fillingPlaylist -or -not $script:playlistShown) { return }
    # A playlist without a name of its own takes the mode's.
    $before = $script:playlistShown.Mode
    if ($playlistMode.SelectedIndex -gt 0 -and ($playlistName.Text -eq $newPlaylist -or ($before -and $playlistName.Text -eq $before))) { $playlistName.Text = [string]$playlistMode.SelectedItem }
    Update-PlaylistChoices
})

# Schedule
$noMode = 'My saved settings'
$card = Get-Card Schedule 'Mode for each day'
[void](Add-Hint $card 'From midnight to midnight. The server changes over by itself once nobody is in the game, so a match is never cut off.')
foreach ($day in $days.Keys) { $controls["Day$day"] = New-List @($noMode); [void](Add-Row $card $days[$day] '' $controls["Day$day"]) }
$card = Get-Card Schedule 'Bonus XP'
[void](Add-Hint $card 'Choose days, or none for no bonus.')
$row = New-Row '0,0,0,6'
$weekdays = 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
foreach ($day in $weekdays) { $controls["Xp$day"] = New-Switch $false $day; $controls["Xp$day"].Margin = '0,4,14,6'; [void]$row.Children.Add($controls["Xp$day"]) }
[void]$card.Children.Add($row)
$controls.EventFrom = New-Box '' 96; $controls.EventTo = New-Box '' 96
foreach ($key in 'EventFrom', 'EventTo') { $controls[$key].TextAlignment = 'Center' }
[void](Add-Row $card 'From' "This PC's time, like 18:00" $controls.EventFrom); [void](Add-Row $card 'Until' '24:00 = midnight' $controls.EventTo)
[void](Add-Row $card 'Multiply XP by' '2 = double, on top of the XP page' $eventRow)

# News: one item at a time; $script:newsItems holds all of them.
$card = Get-Card News ''
$newsPick = New-Object Windows.Controls.ListBox -Property @{ Tag = [double]138 }; [Windows.Automation.AutomationProperties]::SetName($newsPick, 'News items'); [void]$card.Children.Add($newsPick)
$script:newsShown = -1
$card = Get-Card News 'What it says'
$newsOn = New-Switch $false; [void](Add-Row $card 'Show this item' 'Off keeps it for later' $newsOn)
$title = New-Box '' 420; $title.MaxLength = 160; [void](Add-Row $card 'Title' '' $title)
$body = New-Box '' 420; $body.AcceptsReturn = $true; $body.TextWrapping = 'Wrap'; $body.Height = 130; $body.VerticalScrollBarVisibility = 'Auto'; $body.MaxLength = 3000; [void](Add-Row $card 'Text' '' $body)
$newsPlace = New-List $places.Keys 220; [void](Add-Row $card 'Where' 'The popup shows after the game starts' $newsPlace)
$card = Get-Card News 'When'
$newsTimed = New-Switch $false; [void](Add-Row $card 'Only between two dates' 'It appears and disappears by itself' $newsTimed)
function New-Moment {
    $panel = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
    $day = New-Object Windows.Controls.DatePicker -Property @{ Width = 150; Margin = '0,0,8,0' }; $time = New-Box '' 80; $time.TextAlignment = 'Center'
    [void]$panel.Children.Add($day); [void]$panel.Children.Add($time); @{ Panel = $panel; Day = $day; Time = $time }
}
$newsFrom = New-Moment; $newsUntil = New-Moment
[void](Add-Row $card 'Appears' "Day and time on this PC, like 18:00" $newsFrom.Panel); [void](Add-Row $card 'Disappears' '' $newsUntil.Panel)
$card = Get-Card News 'Background picture'
$preview = New-Object Windows.Controls.Image -Property @{ Height = 190; HorizontalAlignment = 'Left'; Margin = '0,0,0,8' }; [void]$card.Children.Add($preview)
function Show-Picture($item) {
    $file = if ($item.Source) { $item.Source } else { "$($script:servers[0])\backend\assets\news\$($item.Image)" }
    $preview.Source = $null
    if (-not (Test-Path -LiteralPath $file)) { return }
    # Read through memory, so the file stays free to replace.
    $image = New-Object Windows.Media.Imaging.BitmapImage
    $image.BeginInit(); $image.CacheOption = 'OnLoad'; $image.DecodePixelHeight = 380; $image.StreamSource = New-Object IO.MemoryStream (, [IO.File]::ReadAllBytes($file)); $image.EndInit()
    $preview.Source = $image
}
Add-Actions $card @(
    (New-Action 'Choose a picture...' {
        $dialog = New-Object Microsoft.Win32.OpenFileDialog -Property @{ Title = 'Choose a background picture'; Filter = 'Pictures|*.png;*.jpg;*.jpeg;*.bmp' }
        if ($dialog.ShowDialog($window)) {
            $item = $script:newsItems[$script:newsShown]; $before = $item.Source; $item.Source = $dialog.FileName
            try { Show-Picture $item } catch { $item.Source = $before; Show-Picture $item; throw 'That picture could not be opened.' }
            Update-Dirty; 'Press Save to use this picture. Wide pictures, twice as wide as high, fit best.'
        }
    })
    (New-Action 'Use the normal picture' { $item = $script:newsItems[$script:newsShown]; $item.Source = ''; $item.Image = $script:newsPicture; Show-Picture $item; Update-Dirty })
) '0,0,0,-8'
function Get-NewsState($item) {
    if (-not $item.Title.Trim()) { return 'Empty' }
    if (-not $item.Enabled) { return 'Off' }
    if (-not $item.Timed) { return 'Showing' }
    $from = ConvertTo-Moment $item.FromDay $item.FromTime; $until = ConvertTo-Moment $item.UntilDay $item.UntilTime; $now = [DateTime]::Now
    if (-not $from -or -not $until -or $until -le $from) { return 'Check the dates' }
    if ($now -lt $from) { "Starts $($from.ToString('d MMM'))" } elseif ($now -ge $until) { "Ended $($until.ToString('d MMM'))" } else { "Until $($until.ToString('d MMM'))" }
}
function Update-NewsItem {
    if ($script:newsShown -lt 0) { return }
    $item = $script:newsItems[$script:newsShown]
    $item.Title = $title.Text; $item.Body = $body.Text; $item.Enabled = [bool]$newsOn.IsChecked; $item.Place = $newsPlace.SelectedIndex; $item.Timed = [bool]$newsTimed.IsChecked
    foreach ($end in @(@{ Name = 'From'; Box = $newsFrom }, @{ Name = 'Until'; Box = $newsUntil })) {
        $item["$($end.Name)Day"] = $(if ($end.Box.Day.SelectedDate) { ([DateTime]$end.Box.Day.SelectedDate).ToString('yyyy-MM-dd') } else { '' }); $item["$($end.Name)Time"] = $end.Box.Time.Text.Trim()
    }
    foreach ($box in $newsFrom, $newsUntil) { $box.Panel.IsEnabled = $item.Timed }
}
function Show-NewsItem([int]$index) {
    $script:newsShown = -1
    $item = $script:newsItems[$index]
    $title.Text = $item.Title; $body.Text = $item.Body; $newsOn.IsChecked = $item.Enabled; $newsPlace.SelectedIndex = $item.Place; $newsTimed.IsChecked = $item.Timed
    foreach ($end in @(@{ Name = 'From'; Box = $newsFrom }, @{ Name = 'Until'; Box = $newsUntil })) {
        $moment = ConvertTo-Moment $item["$($end.Name)Day"] '00:00'; $end.Box.Day.SelectedDate = $moment; $end.Box.Time.Text = $item["$($end.Name)Time"]; $end.Box.Panel.IsEnabled = $item.Timed
    }
    Show-Picture $item
    $script:newsShown = $index
}
# The four cards on top, with what each item is doing.
function Update-NewsList {
    $texts = @(foreach ($item in $script:newsItems) { "$(if ($item.Title.Trim()) { $item.Title.Trim() } else { 'New item' })|$(Get-NewsState $item)" })
    if ("$texts" -eq $script:newsTexts) { return }
    $script:newsTexts = "$texts"; $index = [math]::Max(0, $newsPick.SelectedIndex); $script:fillingNews = $true
    $newsPick.Items.Clear()
    foreach ($text in $texts) { $cut = $text.LastIndexOf('|'); [void]$newsPick.Items.Add([pscustomobject]@{ Name = $text.Substring(0, $cut); About = $text.Substring($cut + 1) }) }
    $newsPick.SelectedIndex = $index; $script:fillingNews = $false
}
$newsPick.Add_SelectionChanged({ param($sender, $e) $e.Handled = $true; if ($script:fillingNews -or $newsPick.SelectedIndex -lt 0) { return }; Update-NewsItem; Show-NewsItem $newsPick.SelectedIndex })

# Discord
$card = Get-Card Discord 'Your channel'
$controls.Webhook = New-Object Windows.Controls.PasswordBox -Property @{ Width = 420 }
[void](Add-Row $card 'Webhook address' 'Empty = no posts' $controls.Webhook)
$card = Get-Card Discord 'How to get the address'
[void](Add-Hint $card "1. In Discord, open your channel's settings.`n2. Choose Integrations, then Webhooks, then New Webhook.`n3. Press Copy Webhook URL and paste it above." '0,0,0,8')
[void](Add-Hint $card 'Posts include player names. Anyone who has the address can post in your channel, so keep it private.' '0')

# Scripts, own maps and the live view: one small web page of the server itself (server/studio).
function Get-CreatorPort { $port = Read-Ini 'StudioPort'; if ($port -match '^\d+$') { [int]$port } else { 20096 } }
function Test-Port([int]$port) { $client = New-Object Net.Sockets.TcpClient; try { $client.ConnectAsync('127.0.0.1', $port).Wait(400) } catch { $false } finally { $client.Dispose() } }
function Open-Creator([string]$page) {
    $port = Get-CreatorPort
    if (-not (Test-Port $port)) {
        $main = "$($script:servers[0])\studio\src\main.cjs"
        if (-not (Test-Path -LiteralPath $main)) { throw 'This part is not built yet. Close the server and run "Build Everything.bat" once.' }
        $node = Get-Command node.exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $node) { throw 'Node.js was not found. Run "Build Everything.bat" once.' }
        Start-Process $node.Source -ArgumentList "`"$main`" `"$($script:servers[0])`" --idle-exit" -WindowStyle Hidden
        for ($i = 0; $i -lt 25 -and -not (Test-Port $port); $i++) { Start-Sleep -Milliseconds 200 }
        if (-not (Test-Port $port)) { throw 'The page did not start. Try again in a moment.' }
    }
    Start-Process "http://127.0.0.1:$port/#$page"
    'Opening in your browser...'
}
foreach ($tool in @(
    @{ Title = 'Scripts'; About = 'Make things happen in a match: heal on kills, boss fights, random events. Start from a template, an empty page, or choose from lists without any code.'; Page = 'scripts' }
    @{ Title = 'Map creator'; About = 'Turn a map into your own: pads, teleporters, danger zones, start points and an arena edge that can shrink. The buildings stay as they are.'; Page = 'maps' }
    @{ Title = 'Live view'; About = 'Watch the match on a map, with buttons for each player. You can also start a match with only bots to try things.'; Page = 'live' }
)) {
    $button = New-Action 'Open' ([scriptblock]::Create("Open-Creator '$($tool.Page)'")) 'Primary'; $button.Margin = '0'
    [void](Add-Row (Get-Card Studio $tool.Title) $tool.About '' $button)
}
$card = Get-Card Studio 'Text in the game menu'
$controls.MenuText = New-Box '' 420; $controls.MenuText.MaxLength = 160; [void](Add-Row $card 'Text' 'Empty = nothing' $controls.MenuText)
[void](Add-Hint $card 'Shows at the bottom of the menu, for players who use your own game client. Scripts can put text on the screen during a match.' '0,6,0,0')
$card = Get-Card Studio 'Live view on your phone'
$controls.HomeNetwork = New-Switch $false; [void](Add-Row $card 'Allow devices at home' 'They need the PIN. They can use the match buttons, but not change scripts or maps.' $controls.HomeNetwork)
$controls.StudioPin = New-Box '' 160; $controls.StudioPin.MaxLength = 32; [void](Add-Row $card 'PIN' '4 or more letters or digits' $controls.StudioPin)
$phoneNote = Add-Hint $card '' '0,6,0,0'
function Update-Phone {
    $address = try { [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object { $_.OperationalStatus -eq 'Up' -and $_.GetIPProperties().GatewayAddresses.Count } | ForEach-Object { $_.GetIPProperties().UnicastAddresses } | Where-Object { $_.Address.AddressFamily -eq 'InterNetwork' } | ForEach-Object { [string]$_.Address } | Select-Object -First 1 } catch { }
    $phoneNote.Text = if ($address) { "After saving, open http://$($address):$((Get-CreatorPort) + 100) on your phone while the server runs. If Windows asks, allow Node.js on private networks." } else { 'This PC is not connected to a network now.' }
}
$pages.Studio.Nav.Add_Checked({ Update-Phone })

# Maps and stats
function Open-Studio([string]$page) {
    $node = Get-Command node.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $node) { throw 'Node.js was not found. Run "Build Everything.bat" once.' }
    Start-Process $node.Source -ArgumentList "`"$PSScriptRoot\Tools\studio.cjs`" `"$($script:servers[0])`" $page" -WindowStyle Hidden
    'Opening in your browser...'
}
foreach ($tool in @(
    @{ Title = 'Spawn editor'; About = 'See every map from above and drag the spawn points where you want them, for example close together for 1v1.'; Page = 'maps' }
    @{ Title = 'Match history'; About = 'The latest matches: who played, who won, the best player and everybody''s scores.'; Page = 'matches' }
    @{ Title = 'Player stats'; About = 'Kills, wins, levels and playing time of everyone on your server.'; Page = 'stats' }
)) {
    $button = New-Action 'Open' ([scriptblock]::Create("Open-Studio '$($tool.Page)'")); $button.Margin = '0'
    [void](Add-Row (Get-Card Maps $tool.Title) $tool.About '' $button)
}

# Players
$account = New-List @() 300; $script:accounts = @()
function Update-Accounts {
    $chosen = if ($account.SelectedIndex -ge 0) { $script:accounts[$account.SelectedIndex].id } else { '' }
    $account.Items.Clear(); $script:accounts = @()
    $script:accounts = @(Get-Accounts)
    foreach ($entry in $script:accounts) { [void]$account.Items.Add($(if ($entry.banned) { "$($entry.name)  (banned)" } else { $entry.name })) }
    if ($script:accounts) { $account.SelectedIndex = [math]::Max(0, [array]::IndexOf(@($script:accounts.id), $chosen)) }
    "$($script:accounts.Count) player$(if ($script:accounts.Count -ne 1) { 's' }) with an account here."
}
function Get-Account { if ($account.SelectedIndex -lt 0) { throw 'Choose a player first.' }; $script:accounts[$account.SelectedIndex] }
function Read-Whole($box, [string]$what, [int]$min, [int]$max) {
    $text = $box.Text.Trim()
    if ($text -notmatch '^\d{1,6}$' -or [int]$text -lt $min -or [int]$text -gt $max) { throw "$what must be a whole number from $min to $max." }
    [int]$text
}
$card = Get-Card Players 'Player'
[void](Add-Row $card 'Who' '' $account)
Add-Actions $card @((New-Action 'Refresh the list' { Update-Accounts }), (New-Action 'Unban' { $player = Get-Account; [void](Send-Backend "unban $($player.id)"); [void](Update-Accounts); "$($player.name) can sign in again." }),
    (New-Action 'Ban' {
        $player = Get-Account
        if (Confirm-Action "Ban $($player.name)? They cannot sign in until you unban them." 'Ban') { [void](Send-Backend "ban $($player.id)"); [void](Update-Accounts); "$($player.name) is banned." }
    } 'Danger'))
$card = Get-Card Players 'Give XP'
$xp = New-Box '5000' 120; $xp.TextAlignment = 'Center'; [void](Add-Row $card 'How much' 'Up to 999999' $xp)
Add-Actions $card @((New-Action 'Give XP' { $player = Get-Account; $amount = Read-Whole $xp 'The XP' 1 999999; [void](Send-Backend "grant-xp $($player.id) $amount"); "$($player.name) got $amount XP. They see it after going back to the menu." }))
$card = Get-Card Players 'Items'
$category = New-List $categories 220; $category.SelectedIndex = 0; [void](Add-Row $card 'Which items' 'All items of one kind' $category)
Add-Actions $card @((New-Action 'Unlock them all' { $player = Get-Account; [void](Send-Backend "grant $($player.id) $($category.SelectedItem)"); "$($player.name) now has every item in $($category.SelectedItem)." }),
    (New-Action 'Take them away' {
        $player = Get-Account
        if (Confirm-Action "Take every item in $($category.SelectedItem) away from $($player.name), also the ones they earned?" 'Take away') { [void](Send-Backend "revoke $($player.id) $($category.SelectedItem)"); "$($player.name) no longer has $($category.SelectedItem)." }
    } 'Danger'))

# Live match
$who = New-List @('Everyone') 300; $who.SelectedIndex = 0; $script:targets = @('all')
function Update-Players {
    $chosen = Get-Chosen
    $who.Items.Clear(); [void]$who.Items.Add('Everyone'); $script:targets = @('all'); $who.SelectedIndex = 0
    $connected = @(Get-Players)
    foreach ($player in $connected) { [void]$who.Items.Add("$($player.Name)  ($($player.World))"); $script:targets += $player.Id }
    $who.SelectedIndex = [math]::Max(0, [array]::IndexOf($script:targets, $chosen))
    "$($connected.Count) player$(if ($connected.Count -ne 1) { 's' }) connected."
}
function Get-Chosen { $script:targets[[math]::Max(0, $who.SelectedIndex)] }
function New-LiveAction([string]$text, [scriptblock]$action) {
    $button = New-Action $text $action
    $button.Tag = [scriptblock]::Create("`$answer = & { $action }; if (`$answer) { `"$($text): done for `$answer.`" }"); $button
}
$card = Get-Card Live 'Who'
[void](Add-Row $card 'Player' 'The buttons below work on them' $who)
Add-Actions $card @((New-Action 'Refresh' { Update-Players }), (New-Action 'Kick' {
    if ((Get-Chosen) -eq 'all') { throw 'Choose one player to kick.' }
    $name = [string]$who.SelectedItem
    if (Confirm-Action "Kick $($name)?" 'Kick') { [void](Invoke-Live (Get-Chosen) 'kick' '' @('match', 'practice', 'menu')); [void](Update-Players); "$name is kicked." }
} 'Danger'))
$card = Get-Card Live 'Help them'
Add-Actions $card @((New-LiveAction 'Heal' { Invoke-Live (Get-Chosen) 'heal' }), (New-LiveAction 'Refill ammo' { Invoke-Live (Get-Chosen) 'refill' }), (New-LiveAction 'Fill ultimate' { Invoke-Live (Get-Chosen) 'charge' })) '0,0,0,-8'
$card = Get-Card Live 'Cheats'
foreach ($cheat in @(@{ Label = 'God mode'; On = { Invoke-Live (Get-Chosen) 'godmode' 'on' }; Off = { Invoke-Live (Get-Chosen) 'godmode' 'off' } }
    @{ Label = 'Endless spare ammo'; On = { Invoke-Live (Get-Chosen) 'ammo' 'on' }; Off = { Invoke-Live (Get-Chosen) 'ammo' 'off' } }
    @{ Label = 'Unlimited abilities'; On = { Invoke-Live (Get-Chosen) 'unlimited' 'on' @('match') }; Off = { Invoke-Live (Get-Chosen) 'unlimited' 'off' @('match') } })) {
    $row = New-Row; $on = New-LiveAction "$($cheat.Label) on" $cheat.On; $off = New-LiveAction "$($cheat.Label) off" $cheat.Off; $on.Content = 'On'; $off.Content = 'Off'
    $on.Margin = '0,0,8,0'; $off.Margin = '0'
    foreach ($button in $on, $off) { $button.MinWidth = 64; [void]$row.Children.Add($button) }
    [void](Add-Row $card $cheat.Label '' $row)
    foreach ($pair in @(@($on, 'on'), @($off, 'off'))) { [Windows.Automation.AutomationProperties]::SetName($pair[0], "$($cheat.Label) $($pair[1])") }
}
$card = Get-Card Live 'Whole match'
function Add-MatchRow([string]$label, [string]$hint, $boxes, $button) {
    $row = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal' }
    foreach ($box in $boxes) { $box.TextAlignment = 'Center'; $box.Margin = '0,0,8,0'; [void]$row.Children.Add($box) }
    $button.Margin = '0'; $button.MinWidth = 110; [void]$row.Children.Add($button); [void](Add-Row $card $label $hint $row)
}
$minutes = New-Box '10' 70; $alpha = New-Box '0' 70; $bravo = New-Box '0' 70
Add-MatchRow 'Time left' 'Minutes' @($minutes) (New-LiveAction 'Set time' { Invoke-Live (Get-Chosen) 'timeleft' ((Read-Whole $minutes 'The time left' 1 240) * 60) @('match') -Once })
Add-MatchRow 'Score' 'Alpha, then Bravo' @($alpha, $bravo) (New-LiveAction 'Set score' { Invoke-Live (Get-Chosen) 'score' "$(Read-Whole $alpha 'The score' 0 100000) $(Read-Whole $bravo 'The score' 0 100000)" @('match') -Once })
Add-MatchRow 'Bots' 'They respawn' @() (New-LiveAction 'Kill all bots' { Invoke-Live (Get-Chosen) 'botctl' 'all kill' @('match') -Once })

# --- Between the window and the files ---
function Get-Choice([string]$key) { $list = $lists | Where-Object { $_.Key -eq $key }; @($list.Items.Keys)[[math]::Max(0, $controls[$key].SelectedIndex)] }
function Set-Control([string]$key, [string]$value) {
    if ($key -eq 'BotSquad') { Set-Squad $value; return }
    $control = $controls[$key]; $list = $lists | Where-Object { $_.Key -eq $key }
    if ($list) {
        $index = [array]::IndexOf(@($list.Items.Keys | ForEach-Object { $_.ToLower() }), $value.ToLower())
        $control.SelectedIndex = $(if ($index -ge 0) { $index } else { [array]::IndexOf(@($list.Items.Keys), $list.Default) })
    }
    elseif ($control -is [Windows.Controls.CheckBox]) { $control.IsChecked = $value -eq 'true' }
    elseif ($control -is [Windows.Controls.ComboBox]) { $found = $control.Items | Where-Object { $_ -eq $value } | Select-Object -First 1; $control.SelectedItem = $(if ($found) { $found } else { 'Random' }) }
    else { $control.Text = $value }
}
# Everything as it is saved now.
function Read-Saved {
    $controls.Name.Text = Read-Ini 'Name'; $controls.Webhook.Password = Read-Ini 'WebhookURL'
    foreach ($field in $numbers) { $value = Read-Ini $field.Key; $controls[$field.Key].Text = $(if ($value) { $value } else { $field.Default }) }
    foreach ($key in @($lists.Key) + @($switches.Key) + 'Bots') { Set-Control $key (Read-Ini $key) }
    $controls.BotNames.Text = Read-Ini 'BotNames'; Set-Squad (Read-Ini 'BotSquad')
    $controls.MenuText.Text = Read-Ini 'MenuText'; $controls.HomeNetwork.IsChecked = (Read-Ini 'HomeNetwork') -eq 'true'; $controls.StudioPin.Text = Read-Ini 'StudioPin'
    foreach ($category2 in $categories) { Set-Control "Unlock$category2" (Read-Ini $category2) }
    $chosen = @((Read-Ini 'XpEventDays') -split ',' | ForEach-Object { $_.Trim() }); foreach ($day in $weekdays) { $controls["Xp$day"].IsChecked = $chosen -contains $day }
    $hours = @((Read-Ini 'XpEventHours') -split '-' | ForEach-Object { $_.Trim() }); if ($hours.Count -ne 2) { $hours = '00:00', '24:00' }
    $controls.EventFrom.Text = $hours[0]; $controls.EventTo.Text = $hours[1]
    $schedule = Read-Schedule; foreach ($day in $days.Keys) { $controls["Day$day"].SelectedItem = $(if ($schedule[$day]) { $schedule[$day] } else { $noMode }) }
    $script:newsItems = @(Read-News); Show-NewsItem ([math]::Max(0, $newsPick.SelectedIndex)); Update-NewsList
    Initialize-Playlists
    Update-Challenges
    $script:saved = Get-State | ConvertTo-Json -Depth 6 -Compress
}
function Get-State {
    Update-NewsItem; Update-PlaylistItem
    $state = [ordered]@{ Name = $controls.Name.Text; Playlists = @($script:playlists); News = $script:newsItems; Bots = [string]$bots.SelectedItem; BotNames = $controls.BotNames.Text; BotSquad = $controls.BotSquad.Text; MenuText = $controls.MenuText.Text.Trim(); NetworkOn = [bool]$controls.HomeNetwork.IsChecked; Pin = $controls.StudioPin.Text.Trim(); Numbers = [ordered]@{}; Lists = [ordered]@{}; Switches = [ordered]@{}; Unlocks = [ordered]@{}; Schedule = [ordered]@{}
        EventDays = @($weekdays | Where-Object { $controls["Xp$_"].IsChecked }); EventFrom = $controls.EventFrom.Text.Trim(); EventTo = $controls.EventTo.Text.Trim(); Webhook = $controls.Webhook.Password.Trim() }
    foreach ($field in $numbers) { $state.Numbers[$field.Key] = $controls[$field.Key].Text.Trim() }
    foreach ($list in $lists) { $state.Lists[$list.Key] = Get-Choice $list.Key }
    foreach ($switch in $switches) { $state.Switches[$switch.Key] = [bool]$controls[$switch.Key].IsChecked }
    foreach ($category2 in $categories) { $state.Unlocks[$category2] = [bool]$controls["Unlock$category2"].IsChecked }
    foreach ($day in $days.Keys) { $mode = [string]$controls["Day$day"].SelectedItem; $state.Schedule[$day] = $(if ($mode -eq $noMode) { '' } else { $mode }) }
    $state
}
function Test-Dirty { $script:saved -and (Get-State | ConvertTo-Json -Depth 6 -Compress) -cne $script:saved }
function Update-Dirty {
    if (-not $script:page) { return }
    $dirty = Test-Dirty
    $uiSave.IsEnabled = $dirty; $uiDiscard.IsEnabled = $dirty
    # Live pages work at once, so there the buttons appear only while something from another page waits.
    $uiSaveButtons.Visibility = if ($dirty -or -not $pages[$script:page].Live) { 'Visible' } else { 'Collapsed' }
    if ($dirty -and -not $uiMessage.Text) { Show-Message 'You have changes that are not saved.' 'Dim' }
    elseif (-not $dirty -and $uiMessage.Text -like 'You have changes*') { Show-Message '' }
    Update-NewsList; Update-Challenges
    if ((Get-PlaylistTexts) -cne $script:playlistTexts) { Update-PlaylistList }
}
function Get-Server { Get-Process battlecat-gameserver -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith("$($script:servers[0])\", 'OrdinalIgnoreCase') } | Select-Object -First 1 }
function Save-Window {
    $script:failed = $null
    Save-All (Get-State)
    Show-Picture $script:newsItems[$script:newsShown]
    $script:saved = Get-State | ConvertTo-Json -Depth 6 -Compress
    Update-Dirty
    if (-not (Get-Server)) { return 'Saved. It is used the next time the server starts.' }
    if ($script:playlistsChanged) { try { [void](Send-Live 'playlist-sync') } catch { } }
    'Saved. News show at once; everything else starts by itself about half a minute after the last player leaves the game.'
}
function Update-Status {
    $script:online = -1
    if (Get-Server) { try { $script:online = @(Get-Players).Count } catch { } }
    $running = $script:online -ge 0
    $uiLight.Fill = if ($running) { $window.FindResource('Good') } else { '#7A8798' }
    $uiLightText.Text = if (-not $running) { 'Server is off' } elseif ($script:online -eq 1) { 'On, 1 player' } else { "On, $($script:online) players" }
    if ($script:page -eq 'Home') { Update-Home }
}
function Update-Home {
    $running = $script:online -ge 0; $today = Get-TodaysMode; $special = $controls.SpecialMode.SelectedItem; $weapons = $controls.WeaponSet.SelectedItem
    $homeState.Text = if (-not $running) { 'Your server is off.' } elseif ($script:online -eq 0) { 'Your server is on. Nobody is playing.' } else { "Your server is on. Connected: $($script:online)." }
    $homeNote.Text = if ($running) { 'To stop it, use the server panel window.' } else { 'You can change settings now; they are used when it starts.' }
    $startButton.Visibility = if ($running) { 'Collapsed' } else { 'Visible' }
    $lines = @()
    $lines += if ($today) { "Mode today: $today (from your schedule)" } elseif ($special -ne 'Off') { "Mode: $special" } else { 'Mode: your own settings' }
    if (-not $today -and $weapons -ne 'Normal') { $lines += "Weapons: $weapons" }
    $own = @($script:playlists | Where-Object { $_.Enabled -and $_.Mode } | ForEach-Object { if ($_.Name -eq $_.Mode) { $_.Name } else { "$($_.Name) ($($_.Mode))" } })
    if ($own) { $lines += "Playlists with their own mode: $($own -join ', ')" }
    $lines += "XP: player x$($controls.PlayerXpMultiplier.Text), weapon x$($controls.WeaponXpMultiplier.Text), character x$($controls.CharacterXpMultiplier.Text)"
    $lines += "Bots: $($bots.SelectedItem)"
    $lines += "News showing: $(@($script:newsItems | Where-Object { (Get-NewsState $_) -match '^(Showing|Until)' }).Count) of $($script:newsSlots)"
    $homeList.Text = $lines -join "`n"
}
function Update-ModeNote {
    $today = Get-TodaysMode
    $modeNote.Text = if ($today) { "Today your schedule plays $today, so a mode you choose here is used on the days without one." } else { 'Your own changes on those pages are replaced when you use a mode. Keep them first with Save as my mode.' }
}
$pages.Modes.Nav.Add_Checked({ Update-ModeNote })

$uiSave.Add_Click({ try { Show-Message (Save-Window) 'Good' } catch { Show-Failure $_ } })
$uiDiscard.Add_Click({ Read-Saved; Show-Message 'Back to what was saved.' 'Good'; Update-Dirty })
$uiReset.Add_Click({
    foreach ($field in $numbers) { if ($field.Page -eq $script:page) { $controls[$field.Key].Text = $field.Default } }
    foreach ($list in $lists) { if ($list.Page -eq $script:page) { Set-Control $list.Key $list.Default } }
    foreach ($switch in $switches) { if ($switch.Page -eq $script:page) { $controls[$switch.Key].IsChecked = $false } }
    if ($script:page -eq 'Bots') { $controls.BotNames.Text = ''; Set-Squad ''; Set-Control Bots 'Random' }
    if ($script:page -eq 'Unlocks') { foreach ($category2 in $categories) { $controls["Unlock$category2"].IsChecked = $false } }
    Show-Message 'This page is back to normal. Press Save to keep it.' 'Good'
})

Update-Modes; Read-Saved
# Any change anywhere is noticed a moment later.
$soon = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = '0:0:0.25' }
$soon.Add_Tick({ $soon.Stop(); Update-Dirty })
$changed = { $soon.Stop(); $soon.Start() }
$window.AddHandler([Windows.Controls.Primitives.TextBoxBase]::TextChangedEvent, [Windows.Controls.TextChangedEventHandler]$changed)
$window.AddHandler([Windows.Controls.Primitives.Selector]::SelectionChangedEvent, [Windows.Controls.SelectionChangedEventHandler]$changed)
foreach ($name2 in 'Checked', 'Unchecked') { $window.AddHandler([Windows.Controls.Primitives.ToggleButton]::"${name2}Event", [Windows.RoutedEventHandler]$changed) }
$controls.Webhook.Add_PasswordChanged($changed)
$poll = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = '0:0:5' }
$poll.Add_Tick({ Update-Status })
$window.Add_PreviewKeyDown({ param($sender, $e) if ($e.Key -eq 'S' -and [Windows.Input.Keyboard]::Modifiers -eq 'Control') { $e.Handled = $true; if (Test-Dirty) { try { Show-Message (Save-Window) 'Good' } catch { Show-Failure $_ } } } })
$window.Add_Closing({
    param($sender, $e)
    if (-not (Test-Dirty)) { return }
    $answer = [Windows.MessageBox]::Show($window, 'Save your changes before closing?', 'Easy Settings', 'YesNoCancel', 'Question')
    if ($answer -eq 'Cancel') { $e.Cancel = $true }
    if ($answer -eq 'Yes') { try { [void](Save-Window) } catch { $e.Cancel = $true; Show-Failure $_ } }
})
$window.Dispatcher.Add_UnhandledException({ param($sender, $e) $e.Handled = $true; Show-Message $e.Exception.Message 'Bad' })
$script:online = -1
$pages.Home.Nav.IsChecked = $true
if (-not $SelfTest) { Update-Status; $poll.Start(); [void]$window.ShowDialog() }
