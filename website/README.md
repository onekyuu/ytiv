# Ytiv 静态网站

只需发布 [ytiv/](ytiv/) 目录。站点包含简体中文、英文（`en/`）和日文（`ja/`）的首页、隐私政策与服务条款。页面直接引用 `/ytiv/assets/`，无需编译、后端服务或 Google 凭据。

## 本地预览

在仓库根目录运行以下命令，再打开 [本机首页](http://127.0.0.1:8216/ytiv/)。直接双击 HTML 文件无法解析站点的绝对路径。

```sh
python3 -m http.server 8216 --bind 127.0.0.1 --directory website
```

更新后三语一起检查。在仓库根目录运行 `node --test .github/tests/website.test.mjs`，再用浏览器检查语言切换、下载指引、深色和窄屏排版。

## 在阿里云 ECS 部署到 keyu.wang

以下步骤假设 Linux 主机使用 systemd 管理 Nginx，有 Bash、unzip、GNU coreutils 和可执行 sudo 的 SSH 账号。域名已有 HTTPS 主站时，保留原站点、证书和反向代理，仅新增 `/ytiv` 与 `/ytiv/` 两条规则。

### 1. 核对入口

- 已有主站时，先确认流量到达哪台 Nginx。`/ytiv/` 是路径，无需新增 DNS 记录。若前面有 CDN 或负载均衡，确认它将此路径转发到目标源站。
- 新建站点时，先把根域名的 [A 记录](https://help.aliyun.com/zh/dns/pubz-add-website-parsing)指向 ECS 公网 IP。检查[安全组](https://help.aliyun.com/zh/ecs/user-guide/start-using-security-groups)与主机防火墙，允许 HTTPS 443，按需允许 HTTP 80，SSH 仅对可信管理地址开放。无需开放 8216。先按[阿里云 Nginx 证书说明](https://help.aliyun.com/zh/ssl-certificate/install-ssl-certificates-on-nginx-servers-or-tengine-servers)为 `keyu.wang` 配好 HTTPS。
- 中国内地节点先核对 [ICP 备案](https://help.aliyun.com/zh/icp-filing/basic-icp-service/user-guide/icp-filing-application-overview)和[页脚备案号链接](https://help.aliyun.com/zh/icp-filing/basic-icp-service/support/website-to-add-the-record-number-faq)。复核许可条款、政策日期和实际日志保存期限。确认 `works@keyu.email` 可以收信，地址仅在六份政策正文出现。

### 2. 从 Mac 上传

在仓库根目录运行。先把 `deploy@203.0.113.10` 换成实际 SSH 账号和公网 IP，也可使用 SSH 别名。已有同名部署包时可以跳过打包命令。

```sh
server=deploy@203.0.113.10
git archive --format=zip --output="$HOME/ytiv-website.zip" HEAD:website ytiv
scp "$HOME/ytiv-website.zip" "${server}:ytiv-website.zip"
ssh "$server"
```

### 3. 在 ECS 发布静态文件

以下命令在服务器上运行。每次将文件解到独立目录，检查后切换 `current` 链接。记录输出的旧版本路径，便于回滚。首次发布没有旧版本。

```bash
(
  set -eu
  base=/var/www/ytiv-site
  stage=$(mktemp -d)
  unzip -q "$HOME/ytiv-website.zip" -d "$stage"
  for lang in "" en/ ja/; do
    for page in "" privacy/ terms/; do
      test -s "$stage/ytiv/${lang}${page}index.html"
    done
  done
  test -s "$stage/ytiv/assets/site.css"
  sudo install -d -m 755 "$base/releases"
  release=$(sudo mktemp -d "$base/releases/site.XXXXXXXX")
  sudo cp -R "$stage/ytiv" "$release/"
  sudo chmod -R u=rwX,go=rX "$release"
  echo "新版本 $release"
  if [ -L "$base/current" ]; then
    echo "旧版本 $(readlink "$base/current")"
  fi
  sudo ln -s "$release" "$release.next"
  sudo mv -Tf "$release.next" "$base/current"
)
```

确认 `/var/www/ytiv-site/current/ytiv/index.html` 存在。后续只更新网页时，重复第 2、3 步并执行第 5 步，无需重载 Nginx。

### 4. 给现有 Nginx 站点添加路径

运行 `sudo nginx -T 2>&1 | less`，搜索 `server_name keyu.wang` 和相邻的 `# configuration file` 行，定位实际接收请求的站点文件。通常是监听 443 的块。若 HTTPS 由负载均衡终止，则修改接收回源请求的块。不要公开粘贴完整配置。

将以下示例路径换成找到的文件。备份保存在 Nginx 加载目录之外。

```bash
conf=$(readlink -f /etc/nginx/conf.d/keyu.wang.conf)
backup="/root/keyu.wang.$(date +%Y%m%d%H%M%S).bak"
sudo cp -L "$conf" "$backup"
echo "$backup"
sudoedit "$conf"
```

在该 `server { ... }` 内与原来的 `location /` 平级加入以下配置。已有同路径规则时先合并。若存在作用于整个 server 的跳转、认证或错误页回退，需确认它们不会截走 Ytiv 请求。

```nginx
location = /ytiv {
    return 301 /ytiv/$is_args$args;
}

location ^~ /ytiv/ {
    root /var/www/ytiv-site/current;
    index index.html;
    try_files $uri $uri/ =404;
}
```

[Nginx 的 root](https://nginx.org/en/docs/http/ngx_http_core_module.html#root) 会拼接整个请求路径，因此末尾不再加 `/ytiv`。确认全局 `http` 块加载了 `mime.types`。保存后执行以下命令，只有配置检查成功才会重载。

```sh
sudo nginx -t && sudo systemctl reload nginx
```

### 5. 公网验收与回滚

在本机终端验证主站保持原样、无斜杠入口跳转到 `/ytiv/`、九个页面返回各自的标题、CSS 类型是 `text/css`，不存在的文件返回 404。

```sh
curl -sSI https://keyu.wang/
curl -sSI https://keyu.wang/ytiv
for lang in "" en/ ja/; do
  for page in "" privacy/ terms/; do
    curl -fsS "https://keyu.wang/ytiv/${lang}${page}" | grep '<title>'
  done
done
curl -sSI https://keyu.wang/ytiv/assets/site.css
curl -sSI https://keyu.wang/ytiv/missing.txt
```

再用无痕窗口确认手机布局、图片、语言切换、政策和邮箱链接，无需登录或验证码。仓库公开后，退出 GitHub 确认[最新发行版](https://github.com/onekyuu/ytiv/releases/latest)及安装说明可用。

- 如果主站异常，在服务器原 SSH 会话执行 `sudo cp "$backup" "$conf" && sudo nginx -t && sudo systemctl reload nginx`。换会话后先恢复两个变量的实际值。
- 仅需回退网站内容时，将下面的 `old` 替换为第 3 步记录的旧版本路径，在服务器上执行。首次部署可通过恢复站点配置撤下入口。

```bash
old=/var/www/ytiv-site/releases/site.XXXXXXXX
test -s "$old/ytiv/index.html" &&
  sudo ln -s "$old" "$old.next" &&
  sudo mv -Tf "$old.next" /var/www/ytiv-site/current
```

## Google Auth Platform

按 [Google 品牌验证说明](https://developers.google.com/identity/protocols/oauth2/production-readiness/brand-verification)验证 `keyu.wang` 的所有权，在品牌设置中使用以下地址。授权域名只填 `keyu.wang`。

| 项目 | 公开地址 |
| --- | --- |
| 首页 | https://keyu.wang/ytiv/ |
| 隐私政策 | https://keyu.wang/ytiv/privacy/ |
| 服务条款 | https://keyu.wang/ytiv/terms/ |

公开网站不代表 OAuth 审核已通过。提交前另行核对[授权前数据披露](https://developers.google.com/workspace/workspace-api-user-data-developer-policy)、两端真实授权和[敏感权限审核材料](https://developers.google.com/identity/protocols/oauth2/production-readiness/sensitive-scope-verification)。

## 素材

图标取自 macOS 客户端内置图标。首页通过日历示意图展示一小时的写作安排。山湖插画由内置 ImageGen 生成，发布文件为 [lake.webp](ytiv/assets/lake.webp)。
