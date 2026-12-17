# Reads Larp More Better's own launcher (bin\launcher.ps1) and returns its options.ini settings
# (Add-Choice calls: key, label, choices, default, hint) grouped by page and heading, without running it.
# So the settings menu follows whatever version of LMB is installed.
function Get-LmbSchema([string]$launcherPs1) {
    $tokens = $null; $errs = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($launcherPs1, [ref]$tokens, [ref]$errs)
    # simple top-level variables holding literal arrays ($onOff = @(@('On','on'), ...))
    $vars = @{}
    foreach ($a in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] }, $true)) {
        if ($a.Left -is [System.Management.Automation.Language.VariableExpressionAst]) {
            $v = Convert-LmbLiteral $a.Right $null
            if ($null -ne $v) { $vars[$a.Left.VariablePath.UserPath] = $v }
        }
    }
    $cmds = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $n.GetCommandName() -in @('Add-Choice', 'Add-Heading', 'New-Page') }, $true) |
            Sort-Object { $_.Extent.StartOffset }
    $page = 'General'; $head = 'General'
    $groups = New-Object System.Collections.ArrayList
    $cur = $null
    $seen = @{}
    foreach ($c in $cmds) {
        $name = $c.GetCommandName()
        $el = @($c.CommandElements | Select-Object -Skip 1)
        if ($name -eq 'New-Page') { $t = Convert-LmbLiteral $el[0] $vars; if ($t -is [string]) { $page = $t; $head = $t; $cur = $null } else { $page = 'Graphics card'; $head = $page; $cur = $null }; continue }
        if ($name -eq 'Add-Heading') { $t = Convert-LmbLiteral $el[0] $vars; if ($t -is [string]) { $head = $t; $cur = $null }; continue }
        if ($el.Count -lt 4) { continue }
        $key = Convert-LmbLiteral $el[0] $vars; $label = Convert-LmbLiteral $el[1] $vars
        $items = Convert-LmbLiteral $el[2] $vars; $def = Convert-LmbLiteral $el[3] $vars
        $hint = if ($el.Count -ge 5) { Convert-LmbLiteral $el[4] $vars } else { '' }
        if (-not ($key -is [string]) -or -not ($label -is [string]) -or $null -eq $items) { continue }
        if ($seen.ContainsKey($key)) { continue }
        $seen[$key] = $true
        $choices = @(foreach ($i in @($items)) { if ($i -is [array] -and $i.Count -ge 2) { [ordered]@{ label = [string]$i[0]; value = [string]$i[1] } } })
        if (-not $choices.Count) { continue }
        if (-not $cur) { $cur = [ordered]@{ page = $page; title = $head; items = (New-Object System.Collections.ArrayList) }; [void]$groups.Add($cur) }
        [void]$cur.items.Add([ordered]@{ key = $key; label = $label; choices = $choices; default = [string]$def; hint = [string]$hint })
    }
    ,$groups
}
function Convert-LmbLiteral($n, $vars) {
    # a literal string / number / array (possibly nested) or a known variable; anything else: $null
    $L = [System.Management.Automation.Language.StringConstantExpressionAst]
    if ($null -eq $n) { return $null }
    if ($n -is [System.Management.Automation.Language.CommandExpressionAst]) { return Convert-LmbLiteral $n.Expression $vars }
    if ($n -is [System.Management.Automation.Language.PipelineAst]) { if ($n.PipelineElements.Count -eq 1) { return Convert-LmbLiteral $n.PipelineElements[0] $vars }; return $null }
    if ($n -is $L) { return $n.Value }
    if ($n -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) { if (-not $n.NestedExpressions.Count) { return $n.Value }; return $null }
    if ($n -is [System.Management.Automation.Language.ConstantExpressionAst]) { return [string]$n.Value }
    if ($n -is [System.Management.Automation.Language.ParenExpressionAst]) { return Convert-LmbLiteral $n.Pipeline $vars }
    if ($n -is [System.Management.Automation.Language.ArrayExpressionAst]) {
        $out = New-Object System.Collections.ArrayList
        foreach ($st in $n.SubExpression.Statements) {
            $v = Convert-LmbLiteral $st $vars
            if ($null -eq $v) { return $null }
            if ($st -is [System.Management.Automation.Language.PipelineAst] -and $st.PipelineElements[0].Expression -is [System.Management.Automation.Language.ArrayLiteralAst]) { foreach ($x in $v) { [void]$out.Add($x) } } else { [void]$out.Add($v) }
        }
        return ,($out.ToArray())
    }
    if ($n -is [System.Management.Automation.Language.ArrayLiteralAst]) {
        $out = New-Object System.Collections.ArrayList
        foreach ($e in $n.Elements) { $v = Convert-LmbLiteral $e $vars; if ($null -eq $v) { return $null }; [void]$out.Add($v) }
        return ,($out.ToArray())
    }
    if ($n -is [System.Management.Automation.Language.VariableExpressionAst] -and $vars) { $k = $n.VariablePath.UserPath; if ($vars.ContainsKey($k)) { return ,$vars[$k] } }
    $null
}
