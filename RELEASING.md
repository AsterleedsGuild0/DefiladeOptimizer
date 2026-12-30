# 构建与发布

在 `dfl/plugins/` 下的 `plugin.json` 更新版本，更新 README 和 INSTALL.md，新增 `releases/v版本号.md`。在仓库根目录使用 PowerShell 7：

```powershell
$version = (Get-Content ./dfl/plugins/*/plugin.json -Raw | ConvertFrom-Json).version
./package.ps1 -Tag "v$version"
./tests/package.ps1
```

`archive/` 中的 ZIP 不含加载器。面向 main 的 PR、main 推送和手动运行只构建并上传 Actions Artifact。确认 main 构建通过、游戏中加载正常且版本未使用后，执行 `git tag "v$version" HEAD` 和 `git push origin "refs/tags/v$version"`。

推送 v 标签后，工作流校验版本、发布说明和 SHA-256，默认创建正式版并设为 Latest。带预发布标识的标签（如 `v1.4.0-beta.1`、`v1.4.0-rc.1`）只创建预发布，不更改 Latest。修订请递增版本，不要移动旧标签。
