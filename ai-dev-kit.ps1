# AI-Dev-Kit - Claude / Codex Windows 新手配置器
# 建议使用 UTF-8 with BOM 保存，以兼容 Windows PowerShell 5.1 的中文显示。

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$Script:AppName = 'AI-Dev-Kit'
$Script:ClaudeInstallCommand = 'irm https://claude.ai/install.ps1 | iex'
$Script:ClaudeInstallSource = 'https://claude.ai/install.ps1'
$Script:CodexInstallCommand = 'powershell -ExecutionPolicy ByPass -c "irm https://chatgpt.com/codex/install.ps1 | iex"'
$Script:CodexInstallSource = 'https://chatgpt.com/codex/install.ps1'
$Script:CodexNpmInstallCommand = 'npm install -g @openai/codex'
$Script:DeepSeekAnthropicBaseUrl = 'https://api.deepseek.com/anthropic'

function Initialize-Console {
    try {
        $utf8NoBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
        [Console]::OutputEncoding = $utf8NoBom
        $script:OutputEncoding = $utf8NoBom
    } catch {
        # 中文输出编码设置失败时不终止脚本，避免影响主要功能。
    }

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {
        # 旧系统如果不支持这里的设置，安装命令自身仍会给出错误提示。
    }
}

function Write-Section {
    param([Parameter(Mandatory = $true)][string]$Title)

    Write-Host ''
    Write-Host ('=' * 42) -ForegroundColor Cyan
    Write-Host (' {0}' -f $Title) -ForegroundColor Cyan
    Write-Host ('=' * 42) -ForegroundColor Cyan
}

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ("[步骤] {0}" -f $Message) -ForegroundColor Cyan
}

function Write-Ok {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ("[成功] {0}" -f $Message) -ForegroundColor Green
}

function Write-Notice {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ("[提示] {0}" -f $Message) -ForegroundColor Yellow
}

function Write-Fail {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host ("[失败] {0}" -f $Message) -ForegroundColor Red
}

function Pause-ForUser {
    [void](Read-Host '按 Enter 返回主菜单')
}

function Read-YesNo {
    param(
        [Parameter(Mandatory = $true)][string]$Prompt,
        [bool]$DefaultYes = $false
    )

    $suffix = '[y/N]'
    if ($DefaultYes) {
        $suffix = '[Y/n]'
    }

    while ($true) {
        $answer = Read-Host ("{0} {1}" -f $Prompt, $suffix)
        if ([string]::IsNullOrWhiteSpace($answer)) {
            return $DefaultYes
        }

        switch -Regex ($answer.Trim()) {
            '^(y|yes|是|好|确认|继续)$' { return $true }
            '^(n|no|否|不|取消)$' { return $false }
            default { Write-Notice '请输入 y 或 n。' }
        }
    }
}

function Test-Command {
    param([Parameter(Mandatory = $true)][string]$Name)
    return $null -ne (Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function Test-Winget {
    return (Test-Command -Name 'winget')
}

function Get-CommandVersion {
    param(
        [Parameter(Mandatory = $true)][string]$CommandName,
        [string[]]$Arguments = @('--version')
    )

    if (-not (Test-Command -Name $CommandName)) {
        return $null
    }

    try {
        $output = & $CommandName @Arguments 2>&1
        $firstLine = $output | Where-Object { -not [string]::IsNullOrWhiteSpace(($_ | Out-String).Trim()) } | Select-Object -First 1

        if ($null -eq $firstLine) {
            return '已安装，版本读取失败'
        }

        return (($firstLine | Out-String).Trim())
    } catch {
        return '已安装，版本读取失败'
    }
}

function Update-CurrentSessionPath {
    try {
        $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $paths = @($env:Path, $machinePath, $userPath) -join ';'
        $env:Path = ($paths -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique) -join ';'
    } catch {
        Write-Notice 'PATH 刷新失败。如果刚安装完工具，请关闭当前终端后重新打开。'
    }
}

function Invoke-InstallCommandString {
    param(
        [Parameter(Mandatory = $true)][string]$CommandLine,
        [Parameter(Mandatory = $true)][string]$DisplayName
    )

    try {
        Write-Step ("正在执行 {0}。" -f $DisplayName)
        $global:LASTEXITCODE = 0
        Invoke-Expression $CommandLine | Out-Host

        if ($LASTEXITCODE -ne 0) {
            Write-Fail ("{0} 执行完成，但返回了错误码 {1}。" -f $DisplayName, $LASTEXITCODE)
            return $false
        }

        Write-Ok ("{0} 执行完成。" -f $DisplayName)
        return $true
    } catch {
        Write-Fail ("{0} 执行失败：{1}" -f $DisplayName, $_.Exception.Message)
        return $false
    }
}

function Install-WithWinget {
    param(
        [Parameter(Mandatory = $true)][string]$DisplayName,
        [Parameter(Mandatory = $true)][string[]]$PackageIds
    )

    if (-not (Test-Winget)) {
        Write-Fail '未检测到 winget。请先在 Microsoft Store 中更新“应用安装程序 App Installer”，然后重新运行本工具。'
        return $false
    }

    foreach ($packageId in $PackageIds) {
        Write-Step ("准备通过 winget 安装 {0}。" -f $DisplayName)
        Write-Host ("来源：Windows Package Manager winget，包 ID：{0}" -f $packageId)

        try {
            $arguments = @(
                'install',
                '--id', $packageId,
                '--exact',
                '--source', 'winget',
                '--accept-source-agreements',
                '--accept-package-agreements'
            )

            & winget @arguments | Out-Host

            if ($LASTEXITCODE -eq 0) {
                Write-Ok ("{0} 安装命令已完成。" -f $DisplayName)
                return $true
            }

            Write-Notice ("包 ID {0} 未安装成功，错误码：{1}。" -f $packageId, $LASTEXITCODE)
        } catch {
            Write-Notice ("尝试安装包 ID {0} 时出错：{1}" -f $packageId, $_.Exception.Message)
        }
    }

    Write-Fail ("{0} 未安装成功。可以稍后重试，或到对应官网手动安装。" -f $DisplayName)
    return $false
}

function Install-BasicTools {
    Write-Section '一键安装基础工具'
    Write-Host '本功能会先检查本机是否已有 Git、Node.js、npm、Python、VS Code。'
    Write-Host '缺少的工具会优先通过 winget 安装。所有安装来源都会显示在屏幕上。'

    if (-not (Test-Winget)) {
        Write-Fail '未检测到 winget。请先在 Microsoft Store 中更新“应用安装程序 App Installer”，然后重新运行本工具。'
        return
    }

    if (-not (Read-YesNo -Prompt '是否开始检查并安装缺失的基础工具？' -DefaultYes $true)) {
        Write-Notice '已取消基础工具安装。'
        return
    }

    $tools = @(
        @{ Label = 'Git'; Command = 'git'; PackageIds = @('Git.Git') },
        @{ Label = 'Node.js LTS'; Command = 'node'; PackageIds = @('OpenJS.NodeJS.LTS') },
        @{ Label = 'Python 3'; Command = 'python'; PackageIds = @('Python.Python.3.13', 'Python.Python.3.12', 'Python.Python.3') },
        @{ Label = 'Visual Studio Code'; Command = 'code'; PackageIds = @('Microsoft.VisualStudioCode') }
    )

    foreach ($tool in $tools) {
        $version = Get-CommandVersion -CommandName $tool.Command
        if ($null -ne $version) {
            Write-Ok ("{0} 已安装：{1}，跳过。" -f $tool.Label, $version)
            continue
        }

        [void](Install-WithWinget -DisplayName $tool.Label -PackageIds $tool.PackageIds)
        Update-CurrentSessionPath
    }

    if (Test-Command -Name 'npm') {
        Write-Ok ("npm 已安装：{0}" -f (Get-CommandVersion -CommandName 'npm'))
    } else {
        Write-Notice '未检测到 npm。npm 通常随 Node.js 一起安装；如果刚安装 Node.js，请重新打开终端后再检查。'
        if (Read-YesNo -Prompt '是否尝试通过 winget 重新安装 Node.js LTS 来修复 npm？' -DefaultYes $false) {
            [void](Install-WithWinget -DisplayName 'Node.js LTS' -PackageIds @('OpenJS.NodeJS.LTS'))
            Update-CurrentSessionPath
        }
    }

    if (Test-Command -Name 'uv') {
        Write-Ok ("uv 已安装：{0}" -f (Get-CommandVersion -CommandName 'uv'))
    } else {
        Write-Host ''
        Write-Host 'uv 是 Astral 提供的 Python 包和项目管理工具，不是运行 Claude/Codex 的必需项。'
        if (Read-YesNo -Prompt '是否顺手安装 uv？不懂可以选 n' -DefaultYes $false) {
            [void](Install-WithWinget -DisplayName 'uv' -PackageIds @('astral-sh.uv', 'Astral.Uv'))
            Update-CurrentSessionPath
        } else {
            Write-Notice '已跳过 uv。'
        }
    }

    Write-Notice '如果刚安装了新工具，请关闭当前 PowerShell，重新打开后再运行菜单 7 检查环境。'
}

function Show-InstallTroubleshooting {
    param([Parameter(Mandatory = $true)][string]$ToolName)

    Write-Host ''
    Write-Fail ("未能确认 {0} 已安装成功。" -f $ToolName)
    Write-Host '常见原因：'
    Write-Host '1. 网络连接不稳定，下载失败。'
    Write-Host '2. PowerShell 执行策略或安全软件拦截了安装脚本。'
    Write-Host '3. 刚安装完但当前终端没有刷新 PATH。'
    Write-Host '4. 安装程序需要你重新打开 PowerShell。'
    Write-Host '5. 公司或校园网络限制了访问。'
}

function Install-ClaudeCode {
    Write-Section '安装 Claude Code'

    if (Test-Command -Name 'claude') {
        Write-Ok ("检测到 Claude Code：{0}" -f (Get-CommandVersion -CommandName 'claude'))
        if (-not (Read-YesNo -Prompt '是否重新安装或更新 Claude Code？' -DefaultYes $false)) {
            Write-Notice '已跳过 Claude Code 安装。'
            return
        }
    }

    Write-Host '即将使用 Anthropic 官方 Windows PowerShell 安装命令。'
    Write-Host ("来源：{0}" -f $Script:ClaudeInstallSource)
    Write-Host ("安装命令：{0}" -f $Script:ClaudeInstallCommand)

    if (-not (Read-YesNo -Prompt '是否继续安装 Claude Code？' -DefaultYes $true)) {
        Write-Notice '已取消 Claude Code 安装。'
        return
    }

    [void](Invoke-InstallCommandString -CommandLine $Script:ClaudeInstallCommand -DisplayName 'Claude Code 官方安装脚本')
    Update-CurrentSessionPath

    $version = Get-CommandVersion -CommandName 'claude'
    if ($null -ne $version) {
        Write-Ok ("Claude Code 安装检查通过：{0}" -f $version)
        Write-Notice '下一步：运行菜单 8 启动 Claude Code，或运行菜单 4/5 配置 API。'
    } else {
        Show-InstallTroubleshooting -ToolName 'Claude Code'
    }
}

function Install-CodexCli {
    Write-Section '安装 Codex CLI'

    if (Test-Command -Name 'codex') {
        Write-Ok ("检测到 Codex CLI：{0}" -f (Get-CommandVersion -CommandName 'codex'))
        if (-not (Read-YesNo -Prompt '是否重新安装或更新 Codex CLI？' -DefaultYes $false)) {
            Write-Notice '已跳过 Codex CLI 安装。'
            return
        }
    }

    Write-Host '即将使用 OpenAI Codex CLI 官方 Windows PowerShell 安装命令。'
    Write-Host ("来源：{0}" -f $Script:CodexInstallSource)
    Write-Host ("安装命令：{0}" -f $Script:CodexInstallCommand)

    if (-not (Read-YesNo -Prompt '是否继续安装 Codex CLI？' -DefaultYes $true)) {
        Write-Notice '已取消 Codex CLI 安装。'
        return
    }

    $officialOk = Invoke-InstallCommandString -CommandLine $Script:CodexInstallCommand -DisplayName 'Codex CLI 官方安装脚本'
    Update-CurrentSessionPath

    if (-not $officialOk -or -not (Test-Command -Name 'codex')) {
        Write-Notice '官方安装命令没有被确认成功。'
        Write-Host ("可选备用方式：{0}" -f $Script:CodexNpmInstallCommand)
        Write-Host '来源：npm 官方包名 @openai/codex。请只安装这个包名，不要安装来历不明的相似包。'

        if (Test-Command -Name 'npm') {
            if (Read-YesNo -Prompt '是否尝试使用 npm 安装 Codex CLI？' -DefaultYes $true) {
                [void](Invoke-InstallCommandString -CommandLine $Script:CodexNpmInstallCommand -DisplayName 'npm 安装 @openai/codex')
                Update-CurrentSessionPath
            }
        } else {
            Write-Notice '未检测到 npm。请先运行菜单 1 安装 Node.js LTS，然后重新打开终端。'
        }
    }

    $version = Get-CommandVersion -CommandName 'codex'
    if ($null -ne $version) {
        Write-Ok ("Codex CLI 安装检查通过：{0}" -f $version)
        Write-Notice '下一步：运行菜单 9 启动 Codex。'
    } else {
        Show-InstallTroubleshooting -ToolName 'Codex CLI'
    }
}

function ConvertFrom-SecureStringToText {
    param([Parameter(Mandatory = $true)][Security.SecureString]$SecureText)

    if ($SecureText.Length -eq 0) {
        return $null
    }

    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureText)
    try {
        return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    }
}

function Read-HiddenText {
    param([Parameter(Mandatory = $true)][string]$Prompt)

    $secure = Read-Host $Prompt -AsSecureString
    return (ConvertFrom-SecureStringToText -SecureText $secure)
}

function Set-UserEnvironmentVariable {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Value
    )

    try {
        [Environment]::SetEnvironmentVariable($Name, $Value, 'User')
        Set-Item -Path ("Env:\{0}" -f $Name) -Value $Value
        return $true
    } catch {
        Write-Fail ("写入用户环境变量 {0} 失败：{1}" -f $Name, $_.Exception.Message)
        return $false
    }
}

function Remove-UserEnvironmentVariable {
    param([Parameter(Mandatory = $true)][string]$Name)

    try {
        [Environment]::SetEnvironmentVariable($Name, $null, 'User')
        if (Test-Path -Path ("Env:\{0}" -f $Name)) {
            Remove-Item -Path ("Env:\{0}" -f $Name) -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        Write-Fail ("清除用户环境变量 {0} 失败：{1}" -f $Name, $_.Exception.Message)
        return $false
    }
}

function Get-EffectiveEnvironmentVariable {
    param([Parameter(Mandatory = $true)][string]$Name)

    $processValue = [Environment]::GetEnvironmentVariable($Name, 'Process')
    if (-not [string]::IsNullOrWhiteSpace($processValue)) {
        return $processValue
    }

    $userValue = [Environment]::GetEnvironmentVariable($Name, 'User')
    if (-not [string]::IsNullOrWhiteSpace($userValue)) {
        return $userValue
    }

    return [Environment]::GetEnvironmentVariable($Name, 'Machine')
}

function Test-EnvironmentVariableSet {
    param([Parameter(Mandatory = $true)][string]$Name)
    return (-not [string]::IsNullOrWhiteSpace((Get-EffectiveEnvironmentVariable -Name $Name)))
}

function Test-HttpUrl {
    param([Parameter(Mandatory = $true)][string]$Url)

    try {
        $uri = [Uri]$Url
        return ($uri.IsAbsoluteUri -and ($uri.Scheme -eq 'http' -or $uri.Scheme -eq 'https') -and -not [string]::IsNullOrWhiteSpace($uri.Host))
    } catch {
        return $false
    }
}

function Read-CustomBaseUrl {
    Write-Host ''
    Write-Host '你可以直接粘贴完整 Base URL，也可以让工具分步询问地址和端口。'
    Write-Host '示例：'
    Write-Host '  http://127.0.0.1:4000'
    Write-Host '  http://192.168.1.23:4000'
    Write-Host '  https://api.example.com/anthropic'

    if (Read-YesNo -Prompt '是否直接输入完整 Base URL？不懂可以选 n' -DefaultYes $false) {
        while ($true) {
            $baseUrl = (Read-Host '请输入完整 Base URL').Trim()
            if ([string]::IsNullOrWhiteSpace($baseUrl)) {
                Write-Notice 'Base URL 不能为空。'
                continue
            }

            $baseUrl = $baseUrl.TrimEnd('/')
            if (Test-HttpUrl -Url $baseUrl) {
                return $baseUrl
            }

            Write-Notice 'URL 格式不正确，请以 http:// 或 https:// 开头。'
        }
    }

    while ($true) {
        $protocol = (Read-Host '请输入协议：http 或 https，默认 http').Trim().ToLowerInvariant()
        if ([string]::IsNullOrWhiteSpace($protocol)) {
            $protocol = 'http'
        }

        if ($protocol -ne 'http' -and $protocol -ne 'https') {
            Write-Notice '协议只能输入 http 或 https。'
            continue
        }

        $hostName = (Read-Host '请输入网关地址或 IP，默认 127.0.0.1；其他设备可填局域网 IP').Trim()
        if ([string]::IsNullOrWhiteSpace($hostName)) {
            $hostName = '127.0.0.1'
        }
        $hostName = $hostName.TrimEnd('/')
        $hostName = $hostName -replace '^https?://', ''
        $hostName = ($hostName -split '/')[0]

        while ($true) {
            $portText = (Read-Host '请输入端口号，默认 4000').Trim()
            if ([string]::IsNullOrWhiteSpace($portText)) {
                $portText = '4000'
            }

            $port = 0
            if ([int]::TryParse($portText, [ref]$port) -and $port -ge 1 -and $port -le 65535) {
                break
            }

            Write-Notice '端口号应为 1 到 65535 之间的数字。'
        }

        $path = (Read-Host '请输入接口路径，可留空。例如 /anthropic；LiteLLM 通常留空').Trim()
        if (-not [string]::IsNullOrWhiteSpace($path) -and -not $path.StartsWith('/')) {
            $path = '/' + $path
        }
        $path = $path.TrimEnd('/')

        $baseUrl = ('{0}://{1}:{2}{3}' -f $protocol, $hostName, $port, $path)
        if (Test-HttpUrl -Url $baseUrl) {
            Write-Host ("将使用 Base URL：{0}" -f $baseUrl)
            if (Read-YesNo -Prompt '这个地址是否正确？' -DefaultYes $true) {
                return $baseUrl
            }
        } else {
            Write-Notice '拼出的 URL 格式不正确，请重新输入。'
        }
    }
}

function Configure-AnthropicApi {
    Write-Section '配置 Anthropic 官方 API'
    Write-Host '请注意：Anthropic API 会按 API 用量计费，不等同于 Claude Pro/Max 订阅。'
    Write-Host '本工具只会把 API Key 保存到本机“用户级环境变量”，不会上传，也不会在屏幕上显示完整 Key。'

    if (-not (Read-YesNo -Prompt '是否继续配置 Anthropic 官方 API？' -DefaultYes $true)) {
        Write-Notice '已取消 API 配置。'
        return
    }

    $apiKey = Read-HiddenText -Prompt '请粘贴 Anthropic API Key（输入时不会显示）'
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        Write-Fail '没有读取到 API Key，已取消配置。'
        return
    }

    $ok = Set-UserEnvironmentVariable -Name 'ANTHROPIC_API_KEY' -Value $apiKey
    $apiKey = $null
    [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_BASE_URL')
    [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_AUTH_TOKEN')

    if ($ok) {
        Write-Ok 'Anthropic 官方 API 已配置。'
        if (Test-EnvironmentVariableSet -Name 'ANTHROPIC_MODEL') {
            Write-Notice '检测到 ANTHROPIC_MODEL 已设置。如果后续模型名不匹配，可通过菜单 6 一键清除 API 配置后重配。'
        }
        Write-Notice '请关闭当前终端，重新打开 PowerShell，然后运行 claude。'
    }
}

function Configure-DeepSeekForClaudeCode {
    Write-Section '配置 DeepSeek 接入 Claude Code'
    Write-Host '本功能会通过 DeepSeek 的 Anthropic-compatible API 接入 Claude Code。'
    Write-Host '请确认你理解：这不是把 DeepSeek 变成 Claude 模型，而是让 Claude Code 把请求发到 DeepSeek 兼容接口。'
    Write-Host '本工具不会显示或上传你的 DeepSeek API Key。'

    if (-not (Read-YesNo -Prompt '是否继续配置 DeepSeek 接入？' -DefaultYes $true)) {
        Write-Notice '已取消 DeepSeek 配置。'
        return
    }

    $apiKey = Read-HiddenText -Prompt '请粘贴 DeepSeek API Key（输入时不会显示）'
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        Write-Fail '没有读取到 API Key，已取消配置。'
        return
    }

    $keyOk = Set-UserEnvironmentVariable -Name 'ANTHROPIC_API_KEY' -Value $apiKey
    $apiKey = $null
    $baseOk = Set-UserEnvironmentVariable -Name 'ANTHROPIC_BASE_URL' -Value $Script:DeepSeekAnthropicBaseUrl
    [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_AUTH_TOKEN')

    if (Read-YesNo -Prompt '是否手动指定 ANTHROPIC_MODEL？不懂可以选 n' -DefaultYes $false) {
        $model = Read-Host '请输入模型名，例如 deepseek-chat。留空则清除旧模型设置'
        if ([string]::IsNullOrWhiteSpace($model)) {
            [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL')
            Write-Notice '已清除 ANTHROPIC_MODEL。'
        } else {
            [void](Set-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL' -Value $model.Trim())
            Write-Ok 'ANTHROPIC_MODEL 已设置。'
        }
    } else {
        [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL')
        Write-Notice '已跳过模型名设置，并清除了旧的 ANTHROPIC_MODEL。'
    }

    if ($keyOk -and $baseOk) {
        Write-Ok 'DeepSeek 接入配置已完成。'
        Write-Notice '请关闭当前终端，重新打开 PowerShell，然后运行 claude。'
    }
}

function Configure-CustomApiGateway {
    Write-Section '配置自定义 API 网关（可输入端口）'
    Write-Host '适合 LiteLLM、本机代理、局域网代理、公司内部网关等 Anthropic-compatible API 场景。'
    Write-Host '本工具只会写入当前用户的环境变量，不会检测或启动你的网关服务。'
    Write-Host '如果网关在另一台电脑上，请使用那台电脑的局域网 IP，并确认防火墙允许对应端口。'

    if (-not (Read-YesNo -Prompt '是否继续配置自定义 API 网关？' -DefaultYes $true)) {
        Write-Notice '已取消自定义网关配置。'
        return
    }

    $baseUrl = Read-CustomBaseUrl
    if ([string]::IsNullOrWhiteSpace($baseUrl)) {
        Write-Fail '没有读取到 Base URL，已取消配置。'
        return
    }

    $useAuthToken = Read-YesNo -Prompt '是否把密钥保存为 ANTHROPIC_AUTH_TOKEN？不懂可以选 n，使用 ANTHROPIC_API_KEY' -DefaultYes $false
    $secret = Read-HiddenText -Prompt '请输入网关密钥或 API Key（输入时不会显示）'
    if ([string]::IsNullOrWhiteSpace($secret)) {
        Write-Fail '没有读取到密钥，已取消配置。'
        return
    }

    $baseOk = Set-UserEnvironmentVariable -Name 'ANTHROPIC_BASE_URL' -Value $baseUrl

    if ($useAuthToken) {
        $secretOk = Set-UserEnvironmentVariable -Name 'ANTHROPIC_AUTH_TOKEN' -Value $secret
        [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_API_KEY')
    } else {
        $secretOk = Set-UserEnvironmentVariable -Name 'ANTHROPIC_API_KEY' -Value $secret
        [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_AUTH_TOKEN')
    }
    $secret = $null

    if (Read-YesNo -Prompt '是否手动指定 ANTHROPIC_MODEL？不懂可以选 n' -DefaultYes $false) {
        $model = Read-Host '请输入模型名。留空则清除旧模型设置'
        if ([string]::IsNullOrWhiteSpace($model)) {
            [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL')
            Write-Notice '已清除 ANTHROPIC_MODEL。'
        } else {
            [void](Set-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL' -Value $model.Trim())
            Write-Ok 'ANTHROPIC_MODEL 已设置。'
        }
    } else {
        [void](Remove-UserEnvironmentVariable -Name 'ANTHROPIC_MODEL')
        Write-Notice '已跳过模型名设置，并清除了旧的 ANTHROPIC_MODEL。'
    }

    if ($baseOk -and $secretOk) {
        Write-Ok '自定义 API 网关已配置。'
        Write-Notice '请关闭当前终端，重新打开 PowerShell，然后运行 claude。'
    }
}

function Clear-ClaudeApiConfig {
    Write-Section '清除 Claude API 配置'
    Write-Host '这会清除用户级 Claude API 相关环境变量，用于恢复 Claude 账号登录模式。'
    Write-Host '不会删除你的文件，也不会修改系统级环境变量。'

    if (-not (Read-YesNo -Prompt '是否确认清除这些 API 环境变量？' -DefaultYes $false)) {
        Write-Notice '已取消清除操作。'
        return
    }

    $names = @('ANTHROPIC_API_KEY', 'ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_MODEL')
    foreach ($name in $names) {
        [void](Remove-UserEnvironmentVariable -Name $name)
    }

    Write-Ok '已清除 API 环境变量。重新打开终端后，Claude Code 将不再优先使用这些 API 配置。'

    $machineLeft = @()
    foreach ($name in $names) {
        $machineValue = [Environment]::GetEnvironmentVariable($name, 'Machine')
        if (-not [string]::IsNullOrWhiteSpace($machineValue)) {
            $machineLeft += $name
        }
    }

    if ($machineLeft.Count -gt 0) {
        Write-Notice ("检测到系统级环境变量仍存在：{0}。本工具按安全要求没有修改系统级环境变量。" -f ($machineLeft -join '、'))
        Write-Notice '如果你确定要清理系统级变量，请在 Windows“系统属性”或管理员 PowerShell 中手动处理。'
    }
}

function Show-ToolStatus {
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][string]$CommandName
    )

    $version = Get-CommandVersion -CommandName $CommandName
    if ($null -ne $version) {
        Write-Host ("{0}: 已安装（{1}）" -f $Label, $version) -ForegroundColor Green
        return $true
    }

    Write-Host ("{0}: 未安装" -f $Label) -ForegroundColor Yellow
    return $false
}

function Format-EnvStatus {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [bool]$ShowValue = $false
    )

    $value = Get-EffectiveEnvironmentVariable -Name $Name
    if ([string]::IsNullOrWhiteSpace($value)) {
        return ("{0}: 未设置" -f $Name)
    }

    if ($ShowValue) {
        return ("{0}: 已设置（{1}）" -f $Name, $value)
    }

    return ("{0}: 已设置" -f $Name)
}

function Get-ClaudeApiMode {
    $apiKeySet = Test-EnvironmentVariableSet -Name 'ANTHROPIC_API_KEY'
    $authTokenSet = Test-EnvironmentVariableSet -Name 'ANTHROPIC_AUTH_TOKEN'
    $baseUrl = Get-EffectiveEnvironmentVariable -Name 'ANTHROPIC_BASE_URL'

    if (-not [string]::IsNullOrWhiteSpace($baseUrl)) {
        if ($baseUrl -match 'api\.deepseek\.com/anthropic') {
            if ($apiKeySet) {
                return @{
                    Mode = 'DeepSeek API 模式'
                    Description = 'Claude Code 会把请求发送到 DeepSeek 的 Anthropic-compatible API。'
                }
            }

            return @{
                Mode = 'DeepSeek API 模式可能未配完整'
                Description = '检测到了 DeepSeek Base URL，但没有检测到 ANTHROPIC_API_KEY。'
            }
        }

        return @{
            Mode = 'LiteLLM/自定义网关模式'
            Description = '检测到了自定义 Base URL，Claude Code 可能会把请求发送到你配置的网关。'
        }
    }

    if ($apiKeySet) {
        return @{
            Mode = 'Anthropic 官方 API 模式'
            Description = 'Claude Code 会优先使用 ANTHROPIC_API_KEY 访问 Anthropic API。'
        }
    }

    if ($authTokenSet) {
        return @{
            Mode = '自定义授权令牌模式'
            Description = '检测到了 ANTHROPIC_AUTH_TOKEN。请确认这是你主动配置的网关凭据。'
        }
    }

    return @{
        Mode = 'Claude 账号登录模式'
        Description = '未检测到 API 环境变量。运行 claude 时通常会走 Claude 账号登录流程。'
    }
}

function Show-ApiConfigStatus {
    Write-Section 'Claude API 当前配置状态'
    Write-Host '当前检测到：'
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_API_KEY')
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_BASE_URL' -ShowValue $true)
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_AUTH_TOKEN')
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_MODEL')

    $mode = Get-ClaudeApiMode
    Write-Host ''
    Write-Host ("判断：{0}" -f $mode.Mode) -ForegroundColor Cyan
    Write-Host ("说明：{0}" -f $mode.Description)
}

function Test-CurrentEnvironment {
    Write-Section '检查当前环境'

    $missing = New-Object System.Collections.Generic.List[string]

    if (-not (Show-ToolStatus -Label 'Git' -CommandName 'git')) { $missing.Add('Git') }
    if (-not (Show-ToolStatus -Label 'Node.js' -CommandName 'node')) { $missing.Add('Node.js') }
    if (-not (Show-ToolStatus -Label 'npm' -CommandName 'npm')) { $missing.Add('npm') }
    if (-not (Show-ToolStatus -Label 'Python' -CommandName 'python')) { $missing.Add('Python') }
    if (-not (Show-ToolStatus -Label 'VS Code' -CommandName 'code')) { $missing.Add('VS Code') }
    if (-not (Show-ToolStatus -Label 'Claude Code' -CommandName 'claude')) { $missing.Add('Claude Code') }
    if (-not (Show-ToolStatus -Label 'Codex CLI' -CommandName 'codex')) { $missing.Add('Codex CLI') }

    Write-Host ''
    Write-Host 'Claude API 配置：'
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_API_KEY')
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_BASE_URL' -ShowValue $true)
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_AUTH_TOKEN')
    Write-Host (Format-EnvStatus -Name 'ANTHROPIC_MODEL')

    Write-Host ''
    if ($missing.Count -eq 0) {
        Write-Ok '当前环境看起来可以运行 Claude Code 和 Codex。'
    } else {
        Write-Notice ("当前缺少：{0}" -f ($missing -join '、'))
        if ($missing -contains 'Git' -or $missing -contains 'Node.js' -or $missing -contains 'npm' -or $missing -contains 'Python' -or $missing -contains 'VS Code') {
            Write-Notice '建议先运行菜单 1 安装基础工具。'
        }
        if ($missing -contains 'Claude Code') {
            Write-Notice '需要 Claude Code 时，请运行菜单 2。'
        }
        if ($missing -contains 'Codex CLI') {
            Write-Notice '需要 Codex CLI 时，请运行菜单 3。'
        }
    }
}

function Start-ClaudeCode {
    Write-Section '启动 Claude Code'

    if (-not (Test-Command -Name 'claude')) {
        Write-Fail '未检测到 claude 命令。请先运行菜单 2 安装 Claude Code。'
        return
    }

    Write-Notice '即将启动 Claude Code。退出 Claude Code 后会回到本菜单。'
    try {
        & claude
    } catch {
        Write-Fail ("启动 Claude Code 失败：{0}" -f $_.Exception.Message)
    }
}

function Start-CodexCli {
    Write-Section '启动 Codex'

    if (-not (Test-Command -Name 'codex')) {
        Write-Fail '未检测到 codex 命令。请先运行菜单 3 安装 Codex CLI。'
        return
    }

    Write-Notice '即将启动 Codex。退出 Codex 后会回到本菜单。'
    try {
        & codex
    } catch {
        Write-Fail ("启动 Codex 失败：{0}" -f $_.Exception.Message)
    }
}

function Open-ProjectReadme {
    Write-Section '打开项目说明'

    $readmePath = Join-Path -Path $PSScriptRoot -ChildPath 'README.md'
    if (-not (Test-Path -Path $readmePath)) {
        Write-Fail ("没有找到 README.md：{0}" -f $readmePath)
        return
    }

    try {
        Start-Process -FilePath $readmePath
        Write-Ok '已尝试打开 README.md。'
    } catch {
        Write-Fail ("自动打开失败：{0}" -f $_.Exception.Message)
        Write-Host ("你也可以手动打开：{0}" -f $readmePath)
    }
}

function Show-MainMenu {
    try { Clear-Host } catch { }

    Write-Host '========================================' -ForegroundColor Cyan
    Write-Host ' AI-Dev-Kit - Claude / Codex 新手配置器' -ForegroundColor Cyan
    Write-Host '========================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '1. 一键安装基础工具'
    Write-Host '2. 安装 Claude Code'
    Write-Host '3. 安装 Codex CLI'
    Write-Host '4. 配置 Anthropic 官方 API'
    Write-Host '5. 配置 DeepSeek 接入 Claude Code'
    Write-Host '6. 清除 Claude API 配置，恢复账号登录模式'
    Write-Host '7. 检查当前环境'
    Write-Host '8. 启动 Claude Code'
    Write-Host '9. 启动 Codex'
    Write-Host '10. 查看 Claude API 当前配置状态'
    Write-Host '11. 打开项目说明'
    Write-Host '12. 配置自定义 API 网关（可输入端口）'
    Write-Host '0. 退出'
    Write-Host ''
}

function Invoke-MenuChoice {
    param([Parameter(Mandatory = $true)][string]$Choice)

    switch ($Choice.Trim()) {
        '1' { Install-BasicTools; Pause-ForUser; return $false }
        '2' { Install-ClaudeCode; Pause-ForUser; return $false }
        '3' { Install-CodexCli; Pause-ForUser; return $false }
        '4' { Configure-AnthropicApi; Pause-ForUser; return $false }
        '5' { Configure-DeepSeekForClaudeCode; Pause-ForUser; return $false }
        '6' { Clear-ClaudeApiConfig; Pause-ForUser; return $false }
        '7' { Test-CurrentEnvironment; Pause-ForUser; return $false }
        '8' { Start-ClaudeCode; Pause-ForUser; return $false }
        '9' { Start-CodexCli; Pause-ForUser; return $false }
        '10' { Show-ApiConfigStatus; Pause-ForUser; return $false }
        '11' { Open-ProjectReadme; Pause-ForUser; return $false }
        '12' { Configure-CustomApiGateway; Pause-ForUser; return $false }
        '0' { Write-Host '已退出 AI-Dev-Kit。'; return $true }
        default {
            Write-Notice '没有这个选项，请输入菜单中的数字。'
            Pause-ForUser
            return $false
        }
    }
}

function Start-AIDevKit {
    Initialize-Console

    if ($env:OS -ne 'Windows_NT') {
        Write-Notice '当前系统看起来不是 Windows。本工具主要面向 Windows 10 / Windows 11。'
    }

    while ($true) {
        Show-MainMenu
        $choice = Read-Host '请选择功能编号'

        try {
            $shouldExit = Invoke-MenuChoice -Choice $choice
            if ($shouldExit) {
                break
            }
        } catch {
            Write-Fail ("发生错误：{0}" -f $_.Exception.Message)
            Write-Notice '脚本没有继续执行这个步骤。你可以返回主菜单重试，或查看 README 的常见问题。'
            Pause-ForUser
        }
    }
}

Start-AIDevKit
