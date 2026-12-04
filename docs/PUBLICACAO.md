# Publicação

O app é publicado como **site** na Cloudflare Pages (plano gratuito). No celular, ele é instalado
na Tela de Início pelo navegador e abre em tela cheia, como um app.

> **iPhone:** app nativo de iPhone exige Mac, Xcode e conta de desenvolvedor Apple; por isso o
> caminho é o site instalado na Tela de Início pelo Safari. A pasta `android/` continua no projeto
> para quem quiser gerar um APK (`flutter build apk`, que exige JDK 17 e Android SDK).

Nos exemplos abaixo, troque `SEU-PROJETO` pelo nome do seu projeto. Se o nome já estiver em uso
na Cloudflare, ela acrescenta um sufixo (ex.: `meu-financeiro-abc.pages.dev`).

## 1. Configuração de produção

Crie `env/prod.json` (fora do Git) com só as duas chaves abaixo:

```json
{
  "SUPABASE_URL": "https://SEU-PROJETO.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_..."
}
```

**Não** coloque `SITE_URL` nele: sem ele, o link de recuperação de senha usa o próprio endereço
do site. (O `env/dev.example.json` aponta `SITE_URL` para `http://localhost:5310`, só para testes.)

## 2. Cabeçalhos de segurança

```powershell
python tool/gerar_headers.py env/prod.json
```

Gera `web/_headers` (fora do Git, porque contém o endereço do seu Supabase):

- **Content-Security-Policy:** o app só carrega código do próprio site e só se conecta ao seu
  Supabase; qualquer outro endereço é bloqueado pelo navegador.
- `X-Frame-Options: DENY` e `frame-ancestors 'none'`: o site não pode ser embutido em outra página.
- `Strict-Transport-Security`: só HTTPS.
- `X-Robots-Tag: noindex, nofollow` (e a meta `robots`): não aparece em buscadores.
- `Permissions-Policy`: câmera, microfone, localização e pagamentos desligados.

## 3. Compilar e publicar

```powershell
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --dart-define-from-file=env/prod.json
```

Na primeira vez, autorize a ferramenta da Cloudflare **só com as permissões necessárias** e crie
o projeto no Pages:

```powershell
npx --yes wrangler@4 login --scopes account:read user:read pages:write
```

```powershell
npx --yes wrangler@4 pages project create SEU-PROJETO --production-branch main --force
```

Depois, a cada nova versão:

```powershell
npx --yes wrangler@4 pages deploy build/web --project-name SEU-PROJETO --branch main
```

- Não use `wrangler login` sem `--scopes`: ele pede acesso amplo à conta (inclusive cobrança).
- O `--force` só é necessário ao **criar** o projeto: as versões novas do wrangler tentariam criar
  um "Worker", o que exige outras permissões. Depois de criado, `pages deploy` funciona normalmente.
- Os arquivos não têm cache longo (`max-age=0, must-revalidate`): uma publicação nova vale na
  próxima vez que o app for aberto.
- Para voltar a uma versão anterior: painel da Cloudflare → Workers & Pages → seu projeto →
  Deployments → versão desejada → **Rollback**.

## 4. Supabase (Authentication → URL Configuration)

- **Site URL:** `https://SEU-PROJETO.pages.dev`
- **Redirect URLs:** `https://SEU-PROJETO.pages.dev/**` e, para testes locais,
  `http://localhost:5310/**`.

## 5. Instalar no celular

**iPhone:**

1. Abra o endereço do site no **Safari** e entre com seu e-mail e senha.
2. Toque em **Compartilhar** (quadrado com seta) → **Adicionar à Tela de Início** → **Adicionar**.
3. Abra pelo ícone "MF": o app ocupa a tela toda, sem a barra do Safari.

**Android:** no Chrome, menu ⋮ → **Instalar app** (ou **Adicionar à tela inicial**).

No iPhone:

- **Notificações:** o Safari só mostra notificações de sites com servidor de push (que este app
  não usa). Os avisos de contas aparecem no Dashboard e em Contas a pagar.
- **Exportações e backup:** o Safari oferece salvar o arquivo em Arquivos/iCloud Drive.
- **Restaurar backup:** o seletor abre Arquivos/iCloud Drive.
