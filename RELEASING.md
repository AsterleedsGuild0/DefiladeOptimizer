# 构建与预发布

在 `dfl/plugins/` 下的 `plugin.json` 更新版本，更新 README 和 INSTALL.md，新增 `releases/v版本号.md`。在仓库根目录使用 PowerShell 7：

```powershell
$version = (Get-Content ./dfl/plugins/*/plugin.json -Raw | ConvertFrom-Json).version
./package.ps1 -Tag "v$version"
./tests/package.ps1
```

`archive/` 中的 ZIP 不含加载器。面向 main 的 PR、main 推送和手动运行只构建并上传 Actions Artifact。确认 main 构建通过、游戏中加载正常且版本未使用后，执行 `git tag "v$version" HEAD` 和 `git push origin "refs/tags/v$version"`。只有推送 v 标签才会校验版本和发布说明、复核 SHA-256 并创建预发布，不设为 Latest。整合包会自动收录预发布，修订请递增版本，不要移动旧标签。
