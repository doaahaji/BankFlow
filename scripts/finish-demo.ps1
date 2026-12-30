# Runs only against the explicitly selected Docker Desktop demo cluster.
# Invoke from the GitOps repository root, never from another repository.
$ErrorActionPreference = 'Stop'
$repo = (Get-Location).Path
if (!(Test-Path -LiteralPath 'kargo/bundle/stage-prod.yaml') -or !(Test-Path -LiteralPath 'canary/rollout-stable.yaml')) { throw 'Run this script from the Bank Marketing GitOps repository root.' }
$evidence = Join-Path $repo ('evidence/bundle-canary-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $evidence -ErrorAction Stop | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$freight = '2cd4e08318f562b637b984083c44ad31fa15fe36'
$originKey = 'Warehouse/bank-marketing-release-1-0-0'
$v1Image = 'ghcr.io/doaahaji/bank-marketing@sha256:329a41b35fd50fae3bcde98edbc763df1499bedd785784f3f2af5bd207af094a'
$v2Image = 'ghcr.io/doaahaji/bank-marketing@sha256:432f3b032e0983f237c3e3421b1bb4bbe023a75f8bd9452e90886af6bdf147fe'
$v1Kit = 'ghcr.io/doaahaji/bank-marketing-model@sha256:f2fce6340332cef3805c76fedd7ca4748be0d8c7498c0381f2a8fd3419be6029'
$rolloutName = 'bank-marketing-canary-demo'
function Save-Proof([string]$name, [string]$content) {
    [IO.File]::WriteAllText((Join-Path $evidence $name), $content + "`n", $utf8)
}
function Kube([string[]]$a, [string]$inputText) {
    $oldPref = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        if ($PSBoundParameters.ContainsKey('inputText')) { $result = $inputText | & kubectl @a 2>&1 }
        else { $result = & kubectl @a 2>&1 }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $oldPref }
    $text = ($result | ForEach-Object { $_.ToString() }) -join "`n"
    if ($code -ne 0) { throw "kubectl failed: $($a -join ' ')`n$text" }
    return $text
}
function KJson([string[]]$a) { return (Kube -a $a | ConvertFrom-Json) }
function Get-Stage([string]$name) { return (KJson @('-n','bank-marketing','get','stage',$name,'-o','json')) }
function Current-Bundle($s) {
    if (!$s.status.freightHistory -or $s.status.freightHistory.Count -eq 0) { return $null }
    $entry = $s.status.freightHistory[0].items.PSObject.Properties[$originKey]
    if ($entry) { return $entry.Value }
    return $null
}
function Current-Verification($s) {
    if ($s.status.freightHistory -and $s.status.freightHistory[0].verificationHistory) { return $s.status.freightHistory[0].verificationHistory[0] }
    return $null
}
function Wait-ModelV1([string]$namespace) {
    $deadline = (Get-Date).AddMinutes(6)
    $probe = "import urllib.request; print(urllib.request.urlopen('http://bank-marketing-predictor.$namespace.svc.cluster.local/health',timeout=5).read().decode())"
    do {
        try {
            $health = KJson @('-n',$namespace,'exec','deployment/bank-marketing-predictor','--','python','-c',$probe)
            if ($health.version -eq 'v1') { return }
        } catch { }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    throw "V1 did not become ready in $namespace. No further promotion will be attempted."
}
function Save-StageEvidence([string]$name) {
    $s = Get-Stage $name
    $b = Current-Bundle $s
    $v = Current-Verification $s
    if (!$b -or $b.name -ne $freight -or !$v -or $v.phase -ne 'Successful') { throw "$name is not verified on the combined Freight" }
    $isvc = KJson @('-n',$name,'get','inferenceservice','bank-marketing','-o','json')
    $kit = $isvc.metadata.annotations.'mlops.bank-marketing.io/modelkit'
    $image = $isvc.spec.predictor.containers[0].image
    if ($image -ne $v1Image -or $kit -ne $v1Kit) { throw "Incorrect immutable image or ModelKit annotation in $name" }
    $obj = [ordered]@{ stage=$name; freight=$b; verification=$v; image=$image; modelkit=$kit; deploymentName=$isvc.metadata.name; verificationLog=$null }
    if ($v.analysisRun.name) {
        try {
            $uid = (Kube @('-n','bank-marketing','get','analysisrun',$v.analysisRun.name,'-o','jsonpath={.metadata.uid}')).Trim()
            $metric = if ($name -eq 'staging') {'qualite-et-charge'} else {'predict'}
            $jobLog = Kube @('-n','bank-marketing','logs',"job/$uid.$metric.1")
            $obj.verificationLog = $jobLog
            Save-Proof "$name-analysis.log" $jobLog
        } catch { Write-Host "Analysis log not available for $name; the successful AnalysisRun is retained." }
    }
    Save-Proof "$name-bundle.json" ($obj | ConvertTo-Json -Depth 25)
    Write-Host "VERIFIED: $name | combined image + ModelKit | v1" -ForegroundColor Green
}
function Wait-Verified([string]$name) {
    $deadline = (Get-Date).AddMinutes(12)
    $retried = $false
    do {
        $s = Get-Stage $name
        $b = Current-Bundle $s
        if ($b -and $b.name -eq $freight) {
            $v = Current-Verification $s
            if ($v -and $v.phase -eq 'Successful') { Wait-ModelV1 $name; Save-StageEvidence $name; return }
            if ($v -and $v.phase -in @('Failed','Error','Errored','Aborted','Inconclusive')) {
                if ($retried) { throw "Verification failed again in ${name}: $($v.message). Stopping." }
                # Only retry once, after waiting for the expected model. A quality gate is never bypassed.
                Write-Host "Verification did not pass in $name; checking service readiness before one retry."
                if ($v.analysisRun.name) {
                    try {
                        $uid = (Kube @('-n','bank-marketing','get','analysisrun',$v.analysisRun.name,'-o','jsonpath={.metadata.uid}')).Trim()
                        $metric = if ($name -eq 'staging') {'qualite-et-charge'} else {'predict'}
                        $failedLog = Kube @('-n','bank-marketing','logs',"job/$uid.$metric.1")
                        Save-Proof "$name-before-retry.log" $failedLog
                    } catch { }
                }
                Wait-ModelV1 $name
                if (!$v.id) { throw 'Missing verification ID; refusing to guess.' }
                Write-Host (Kube @('-n','bank-marketing','annotate','stage',$name,"kargo.akuity.io/reverify=$($v.id)",'--overwrite'))
                $retried = $true
                $oldId=$v.id
                # Wait for controller to create a new verification, not the previous failure.
                $retryDeadline = (Get-Date).AddMinutes(2)
                do {
                    Start-Sleep -Seconds 4
                    $current = Current-Verification (Get-Stage $name)
                    if ($current -and $current.id -ne $oldId) { break }
                } while ((Get-Date) -lt $retryDeadline)
                if (!$current -or $current.id -eq $oldId) { throw "Kargo did not start reverification for $name." }
            }
        }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    throw "Verification timed out for $name. No further promotion will be attempted."
}
function Get-CanaryCounts {
    $items = (KJson @('-n','dev','get','pods','-l',"app=$rolloutName",'-o','json')).items
    $stable=0; $candidate=0
    foreach ($pod in $items) {
        if (!$pod.metadata.deletionTimestamp -and @($pod.status.conditions | Where-Object { $_.type -eq 'Ready' -and $_.status -eq 'True' }).Count -gt 0) {
            if ($pod.spec.containers[0].image -eq $v1Image) { $stable++ }
            elseif ($pod.spec.containers[0].image -eq $v2Image) { $candidate++ }
        }
    }
    return [PSCustomObject]@{stable=$stable;candidate=$candidate}
}
function Wait-CanaryCounts([int]$stable,[int]$candidate) {
    $deadline=(Get-Date).AddMinutes(8)
    do {
        $counts=Get-CanaryCounts
        if ($counts.stable -eq $stable -and $counts.candidate -eq $candidate) { return $counts }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
    throw "Canary pods did not reach $stable stable and $candidate candidate. Last counts: $($counts | ConvertTo-Json -Compress)"
}
function Measure-Traffic([string]$name,[int]$requests) {
    # Each request uses a new connection to the shared Service; do not port-forward one pod.
    $py = Get-Content -LiteralPath 'canary/sample_traffic.py' -Raw
    $result = Kube -a @('-n','dev','exec','-i','deployment/bank-marketing-predictor','--','python','-',[string]$requests) -inputText $py | ConvertFrom-Json
    Save-Proof "$name-traffic.json" ($result | ConvertTo-Json -Depth 10)
    Write-Host ("$name traffic: " + ($result | ConvertTo-Json -Compress -Depth 10))
    if ($result.successful_requests -ne $requests) { throw "Unexpected inference errors during $name sampling." }
    return $result
}
function Save-CanaryState([string]$name) {
    $rollout = KJson @('-n','dev','get','rollout',$rolloutName,'-o','json')
    $counts = Get-CanaryCounts
    Save-Proof "$name-rollout.json" (([ordered]@{spec=$rollout.spec;status=$rollout.status;readyPodCounts=$counts}) | ConvertTo-Json -Depth 40)
    Save-Proof "$name-pods.txt" (Kube @('-n','dev','get','pods','-l',"app=$rolloutName",'-o','wide'))
}
try {
    if ((Kube @('config','current-context')).Trim() -ne 'docker-desktop') { throw 'Wrong Kubernetes context. Select docker-desktop before running.' }
    Write-Host (Kube @('get','nodes'))
    # No production action until both previous stages have successful verification of the exact bundle.
    Write-Host 'Step 1: verify the existing Dev and Staging combined Freight.' -ForegroundColor Cyan
    Wait-Verified 'dev'
    Wait-Verified 'staging'
    $prod = Get-Stage 'prod'
    $prodBundle = Current-Bundle $prod
    if (!$prodBundle -or $prodBundle.name -ne $freight) {
        Write-Host 'Staging has passed. Production still requires your manual approval.' -ForegroundColor Green
        $approval = Read-Host 'Type PROMOTE to approve the verified v1 combined Freight in production'
        if ($approval -cne 'PROMOTE') { throw 'Production promotion not approved. Stopping safely.' }
        # The stage is intentionally only changed after both checks and explicit operator approval.
        Write-Host (Kube @('apply','--dry-run=server','-f','kargo/bundle/stage-prod.yaml'))
        Write-Host (Kube @('apply','-f','kargo/bundle/stage-prod.yaml'))
        Write-Host (Kube @('create','-f','kargo/bundle/promotion-prod.yaml'))
    }
    Write-Host 'Step 2: verify production still serves v1.' -ForegroundColor Cyan
    Wait-Verified 'prod'
    Save-Proof 'combined-freight.json' (Kube @('-n','bank-marketing','get','freight',$freight,'-o','json'))
    Save-Proof 'stages.txt' (Kube @('-n','bank-marketing','get','stages'))
    Save-Proof 'promotions.txt' (Kube @('-n','bank-marketing','get','promotions','--sort-by=.metadata.creationTimestamp'))
    Save-Proof 'analysisruns.txt' (Kube @('-n','bank-marketing','get','analysisruns','--sort-by=.metadata.creationTimestamp'))
    Write-Host (Kube @('-n','bank-marketing','get','stages'))
    Write-Host 'Step 3: isolated Argo Rollouts Canary in dev (not on the existing KServe endpoint).' -ForegroundColor Cyan
    Write-Host (Kube @('apply','--dry-run=server','-f','canary/rollout-stable.yaml'))
    Write-Host (Kube @('apply','-f','canary/rollout-stable.yaml'))
    $baselinePods=Wait-CanaryCounts 5 0
    Save-CanaryState '01-stable'
    $baseline=Measure-Traffic '01-stable' 30
    if ($baseline.versions.v1 -ne 30 -or $baseline.versions.v2 -ne 0) { throw 'Baseline endpoint did not serve only v1.' }
    $candidateStarted=$false
    try {
        # Canary is paused at the configured 20% weight. No v2 production promotion is attempted.
        $candidateStarted=$true
        Write-Host (Kube @('-n','dev','patch','rollout',$rolloutName,'--type=json','--patch-file','canary/candidate-patch.json'))
        $splitPods=Wait-CanaryCounts 4 1
        Save-CanaryState '02-canary'
        $split=Measure-Traffic '02-canary' 200
        if ($split.versions.v1 -le 0 -or $split.versions.v2 -le 0) { throw 'Both versions were not observed through the shared service.' }
        Write-Host 'Canary traffic sharing observed. Returning to v1 (v2 failed the earlier staging quality gate).' -ForegroundColor Green
    } finally {
        if ($candidateStarted) {
            Write-Host (Kube @('apply','-f','canary/rollout-stable.yaml'))
            $restoredPods=Wait-CanaryCounts 5 0
            Save-CanaryState '03-restored'
        }
    }
    $restored=Measure-Traffic '03-restored' 30
    if ($restored.versions.v1 -ne 30 -or $restored.versions.v2 -ne 0) { throw 'Canary rollback did not return all requests to v1.' }
    # Confirm production was not touched by the independent canary experiment.
    Wait-ModelV1 'prod'
    Save-StageEvidence 'prod'
    $summary = [ordered]@{ completedUTC=(Get-Date).ToUniversalTime().ToString('o'); combinedFreight=$freight; stagesVerified=@('dev','staging','prod'); canaryConfiguredWeight=20; replicas=@{stable=4;candidate=1}; observedTraffic=$split; baseline=$baseline; rollback=$restored; productionVersion='v1'; canaryScope='Separate Rollout and Service in dev; approximate replica-based traffic split; not KServe canary traffic routing or production exposure.' }
    Save-Proof 'summary.json' ($summary | ConvertTo-Json -Depth 20)
    Write-Host "COMPLETED: results saved to $evidence" -ForegroundColor Green
    Write-Host 'Do not publish secrets. The script captured only workload, promotion and analysis records.'
} catch {
    Write-Host ("STOPPED: " + $_.Exception.Message) -ForegroundColor Red
    Write-Host "Partial evidence saved to $evidence. Do not force-promote a failed gate."
    throw
}
