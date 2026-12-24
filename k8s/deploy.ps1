param(
    [string]$Image = 'dockerhub.timeweb.cloud/r4cy/policom:hw2',
    [Parameter(Mandatory)][string]$Kubeconfig
)
$ErrorActionPreference = 'Stop'
if (!(Test-Path -LiteralPath $Kubeconfig -PathType Leaf)) { throw "Missing kubeconfig: $Kubeconfig" }
if ($Image -notmatch '^[a-zA-Z0-9._/:@-]+$') { throw 'Invalid image name' }
$ns = 'garanin-2304'
function Kube {
    kubectl --kubeconfig $Kubeconfig --namespace $ns @args
    if ($LASTEXITCODE) { throw "kubectl failed: $args" }
}
Kube --request-timeout=8s get --raw=/version | Out-Null
Kube apply -f (Join-Path $PSScriptRoot 'namespace.yaml')
if (!(Kube get secret policom --ignore-not-found -o name)) {
    $password = [guid]::NewGuid().ToString('N')
    $secret = @{
        apiVersion = 'v1'; kind = 'Secret'; metadata = @{name = 'policom'}
        stringData = @{
            POSTGRES_PASSWORD = $password
            DB_ADDRESS = "postgres://postgres:${password}@postgres:5432/postgres?sslmode=disable"
            JWT_SECRET = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
            ADMIN_PASSWORD = [guid]::NewGuid().ToString('N')
        }
    }
    $secret | ConvertTo-Json -Depth 4 | kubectl --kubeconfig $Kubeconfig -n $ns create -f -
    if ($LASTEXITCODE) { throw 'Could not create Secret' }
}
foreach ($service in 'postgres','nats','words','update','search','api') {
    $yaml = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot "$service.yaml")
    $yaml.Replace('image: policom:hw2', "image: $Image") | kubectl --kubeconfig $Kubeconfig -n $ns apply -f -
    if ($LASTEXITCODE) { throw "Could not apply $service" }
    $kind = if ($service -eq 'postgres') { 'statefulset' } else { 'deployment' }
    Kube rollout status "$kind/$service" --timeout=180s
}
Kube get 'pods,svc,pvc'
