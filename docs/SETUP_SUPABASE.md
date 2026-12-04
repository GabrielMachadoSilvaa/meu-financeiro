# Configurar o Supabase (Fase 2)

Tempo estimado: 10 minutos. Custo: R$ 0 (plano Free).

## 1. Criar o projeto

1. Crie uma conta em <https://supabase.com> (pode entrar com GitHub).
2. **New project**
   - Name: `meu-financeiro`
   - Database password: gere uma senha forte e guarde no seu gerenciador de senhas
     (ela só é usada para backups via `pg_dump`; o app nunca a usa).
   - Region: **South America (São Paulo)** — menor latência.
3. Aguarde o projeto ficar pronto (~2 min).

## 2. Fechar o cadastro público

Em **Authentication → Sign In / Providers → Email**:

- **Allow new users to sign up**: **desligado**. (O banco também recusa um segundo usuário.)
- **Minimum password length**: 10.

Em **Authentication → URL Configuration**:

- **Site URL**: `http://localhost:5310` (troque pelo endereço público na Fase 10).
- **Redirect URLs**: adicione `http://localhost:5310/**`.

## 3. Criar o banco

1. **SQL Editor → New query**.
2. Cole todo o conteúdo de `supabase/migrations/20261203000100_esquema_inicial.sql`.
3. **Run**. Deve terminar com "Success".
4. Repita, em ordem, com as demais migrações da pasta `supabase/migrations/`
   (`…0200_recorrencia_controle.sql` e `…0300_backup_restauracao.sql`). Todas são
   aditivas: não apagam dados.

## 4. Criar o proprietário (você)

**Authentication → Users → Add user → Create new user**

- E-mail e senha (mín. 10 caracteres, letras e números).
- Marque **Auto Confirm User**.

Um gatilho no banco registra esse usuário como proprietário e cria as categorias padrão.

Conferência opcional no SQL Editor:

```sql
select count(*) as categorias from public.categories;  -- 16
select user_id from private.app_owner;                 -- 1 linha
```

## 5. Ligar o app ao projeto

**Project Settings → API Keys** (ou **Data API**):

- **Project URL** (`https://xxxx.supabase.co`)
- **Publishable key** (`sb_publishable_...`; em projetos antigos, a chave `anon`)

> Nunca use a **secret key** / `service_role` no app. O app se recusa a iniciar com ela.

Copie `env/dev.example.json` para `env/dev.json` e preencha os dois valores.
`env/dev.json` está no `.gitignore` e não vai para o Git.

## 6. Rodar

```powershell
flutter run -d chrome --web-port 5310 --dart-define-from-file=env/dev.json
```

## Backups no plano Free

O plano Free **não tem backup automático**. Use o do próprio app:

- **Configurações → Backup e restauração → Baixar backup** gera um arquivo JSON com todos os
  dados (contas, cartões, lançamentos, investimentos, patrimônio, orçamentos, metas e
  preferências). O arquivo não é criptografado: guarde-o num lugar seguro.
- **Restaurar backup** substitui todos os dados pelos do arquivo, numa única transação no
  banco (função `public.restore_backup`): se qualquer registro for recusado, nada muda.
  Antes de restaurar, o app oferece baixar um backup dos dados atuais.

Alternativas pelo painel do Supabase:

- **Table Editor → (tabela) → Export → CSV** exporta cada tabela; ou
- com o cliente PostgreSQL instalado (`pg_dump`), um dump completo:

```powershell
pg_dump "postgresql://postgres:[SENHA]@db.[REF].supabase.co:5432/postgres" --schema=public --schema=private -f backups/meu_financeiro.sql
```

Guarde os arquivos em `backups/` (fora do Git) ou num local seguro.

## Pausa por inatividade

Projetos Free são pausados após 1 semana sem uso. Com uso diário isso não acontece;
se acontecer, basta clicar em **Restore** no painel (os dados não são perdidos).
