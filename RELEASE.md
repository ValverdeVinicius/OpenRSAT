# Processo de release, tag e build no CI/CD

Este documento descreve como publicar uma nova versão do OpenRSAT: atualizar a
versão, criar a tag, enviar para o GitHub e acompanhar a compilação/publicação
automática dos binários.

## Visão geral do fluxo

O repositório possui três workflows em `.github/workflows/`:

| Workflow | Arquivo | Quando roda | O que faz |
|---|---|---|---|
| Auto version and release tag | `auto-release.yml` | Push em `main` (exceto commit com `[auto-release]`) | Incrementa o patch em `sources/version.inc`, cria commit de bump, cria tag `vX.Y.Z`, faz push e dispara o build |
| Cross-Platform Build OpenRSAT | `build.yml` | Push de tag `v*` ou `workflow_dispatch` | Valida a versão, compila Windows/Linux, gera pacotes `.deb`/`.rpm` e publica o GitHub Release |
| CI | `ci.yml` | Push/PR em `main` ou `workflow_dispatch` | Compila `linux-x64` e disponibiliza o binário como artifact de CI |

Ou seja, uma tag `vX.Y.Z` dispara o pipeline que compila e publica os binários
na página de Releases do GitHub.

> **Importante:** a tag precisa apontar para um commit em que
> `sources/version.inc` contenha exatamente a mesma versão da tag (sem o `v`).
> Exemplo: tag `v0.4.604` exige `VERSION = '0.4.604';` em
> `sources/version.inc`. A etapa `validate` do `build.yml` falha se houver
> divergência.

---

## Pré-requisitos

- Estar no branch `main` e com acesso de push ao repositório.
- Ter permissão para criar/enviar tags.
- Ter as GitHub Actions habilitadas.
- Em **Settings > Actions > General > Workflow permissions**, permitir que os
  workflows tenham permissão de escrita (`Read and write permissions`), pois o
  `auto-release.yml` precisa criar commits, tags e disparar outro workflow com
  o `GITHUB_TOKEN`.
- Opcional: GitHub CLI (`gh`) autenticado (`gh auth login`) para acompanhar e
  disparar workflows pela linha de comando.

---

## Caminho A — Release manual (versão e tag definidas por você)

Use este caminho quando quiser controlar explicitamente a versão (por exemplo,
um incremento de minor `0.4.603 -> 0.5.0`) ou criar a tag manualmente.

### 1. Sincronize o branch `main`

```bash
git checkout main
git fetch --tags origin
git pull --ff-only origin main
```

Se houver alterações locais ainda não commitadas, faça o commit delas antes ou
guarde com `git stash` e restaure depois.

### 2. (Opcional) Valide o build localmente

```bash
./build_local.sh
```

O script executa o `lazbuild --build-mode=linux-x64` em `sources/OpenRSAT.lpi`.
Consulte também [build.md](build.md) para configurar Lazarus/FPC e os pacotes.

### 3. Atualize a versão em `sources/version.inc`

Arquivo atual:

```pascal
const
  VERSION = '0.4.603';
```

Altere para a nova versão, por exemplo:

```pascal
const
  VERSION = '0.4.604';
```

`version.inc` é incluído por `sources/uvisopenrsat.pas` (`{$I version.inc}`) e
é usado tanto no build quanto na tela Sobre e na verificação de atualizações.

### 4. Faça o commit da versão (e das alterações que farão parte da release)

```bash
git add sources/version.inc
# adicione também os demais arquivos da release, se ainda não commitados
git commit -m "Release v0.4.604"
```

Se as alterações de código já foram commitadas anteriormente, basta commitar o
`version.inc`:

```bash
git add sources/version.inc
git commit -m "Bump version to 0.4.604"
```

### 5. Crie a tag anotada

```bash
git tag -a v0.4.604 -m "OpenRSAT 0.4.604"
```

Confira se a tag aponta para o commit correto e se a versão está consistente:

```bash
git show v0.4.604:sources/version.inc
git log --oneline --decorate -3
```

### 6. Envie branch e tag para o GitHub

O ideal é enviar os dois juntos de forma atômica:

```bash
git push --atomic origin main v0.4.604
```

Se o seu Git/servidor não suportar `--atomic`, envie sequencialmente:

```bash
git push origin main
git push origin v0.4.604
```

Ao receber a tag `v0.4.604`, o workflow **Cross-Platform Build OpenRSAT**
(`build.yml`) é iniciado automaticamente. O `auto-release.yml` também é
acionado pelo push em `main`, mas detecta que o `HEAD` já possui uma tag
(`git tag --points-at HEAD`) e não cria outra versão.

> Evite enviar apenas `main` e deixar para criar a tag depois: um push em `main`
> sem tag no `HEAD` faz o `auto-release.yml` criar automaticamente a próxima
> tag de patch.

### 7. Acompanhe o pipeline

Pela interface do GitHub: aba **Actions** > **Cross-Platform Build OpenRSAT**.

Pela linha de comando:

```bash
# Lista as execuções mais recentes
gh run list --limit 10

# Acompanha a execução do workflow de build
gh run watch

# Em caso de falha, vê os logs do job que falhou
gh run view --log-failed
```

### 8. Confira o GitHub Release

Quando tudo termina com sucesso, o job `release` publica automaticamente o
release **OpenRSAT v0.4.604** em:

`https://github.com/ValverdeVinicius/OpenRSAT/releases`

Artefatos esperados:

- `OpenRSAT-linux-x64` — binário Linux principal (obrigatório).
- `OpenRSAT-win64.msi` — instalador Windows x64 (quando a compilação e o
  empacotamento Windows têm sucesso; falhas Windows não bloqueiam a release
  Linux). O binário Windows 32 bits não é mais gerado.
- `OpenRSAT-<versao>-linux-x64.tar.gz` — pacote portátil Linux.
- `OpenRSAT-<versao>-amd64.deb` e `OpenRSAT-<versao>-1*.x86_64.rpm` (nomes
  gerados por `dpkg-deb`/`rpmbuild`) pelo job `package-linux`.
- `OpenRSAT.png` e `SHA256SUMS` com os checksums dos arquivos publicados.
- `.dmg` apenas se o alvo macOS estiver habilitado na matriz do `build.yml`
  (atualmente comentado).

---

## Caminho B — Release automática ao fazer push em `main`

O repositório já está configurado com release automática de patch. Se você não
quer escolher a versão manualmente:

1. Faça o commit das alterações normalmente (sem alterar `version.inc`).
2. Envie para `main`:

   ```bash
   git push origin main
   ```

3. O workflow **Auto version and release tag** (`auto-release.yml`) irá:
   - ler a última tag `v*` (ordenada por versão);
   - calcular a próxima versão incrementando o patch
     (ex.: `v0.4.603 -> v0.4.604`);
   - gravar a nova versão em `sources/version.inc`;
   - criar o commit `[auto-release] Bump version to 0.4.604`;
   - criar e enviar a tag anotada `v0.4.604`;
   - disparar o `build.yml` na tag criada com
     `gh workflow run build.yml --ref v0.4.604`.

4. Depois, atualize seu repositório local para receber o commit de bump e a
   tag:

   ```bash
   git pull --tags origin main
   ```

Observações:

- Commits cuja mensagem contenha `[auto-release]` não disparam o workflow de
  auto-release (evita loop).
- Se o `HEAD` já tiver uma tag, o `auto-release.yml` não faz nada.
- O `auto-release.yml` só incrementa o **patch**; para mudar major/minor
  (ex.: `0.5.0`) use o Caminho A.
- O push da tag feito pelo `GITHUB_TOKEN` não dispara outro workflow por evento
  de push; por isso o próprio `auto-release.yml` executa
  `gh workflow run build.yml --ref <tag>` explicitamente.

---

## O que cada job do `build.yml` faz

1. **`validate`** — compara `GITHUB_REF_NAME` sem o `v` com o valor de
   `sources/version.inc`. Se forem diferentes, falha imediatamente.
2. **`build`** — matriz `win64` e `linux-x64` (o alvo `win32` foi removido):
   - faz checkout com submódulos;
   - baixa e extrai o `mormot2static.7z` para `submodules/mORMot2/static`;
   - instala FPC/Lazarus e vincula os pacotes `.lpk`;
   - executa `lazbuild --build-mode=<target> sources/OpenRSAT.lpi`;
   - publica o artifact `OpenRSAT-<target>`.
   - `linux-x64` é obrigatório; falhas em `win64` têm
     `continue-on-error: true`.
3. **`package-linux`** — baixa o binário `linux-x64` e executa
   `packaging/linux/deb/build.sh` e `packaging/linux/rpm/build.sh` com a versão
   extraída da tag (`${GITHUB_REF_NAME#v}`).
4. **`package-windows`** — baixa o binário `win64`, instala o WiX Toolset 5,
   monta o instalador `OpenRSAT-win64.msi` a partir de
   `packaging/windows/OpenRSAT.wxs` (incluindo o executável, licença,
   traduções e atalho no menu Iniciar) e publica o artifact
   `OpenRSAT-packages-windows`.
5. **`release`** — baixa todos os artifacts, monta o tarball portátil Linux,
   copia `.deb`, `.rpm`, `.msi` e `.dmg` disponíveis, gera `SHA256SUMS` e
   cria/atualiza o GitHub Release com `softprops/action-gh-release`, já
   publicado (`draft: false`) e com `make_latest` calculado pela tag mais
   recente.

Os jobs `package-linux`, `package-windows` e `release` só rodam quando a
referência é uma tag `refs/tags/v*`. O instalador MSI também é o asset usado
pelo auto-update do OpenRSAT no Windows.

---

## Disparar o build manualmente (sem nova tag)

O `build.yml` também aceita `workflow_dispatch`. Para recompilar uma tag já
existente:

```bash
gh workflow run build.yml --ref v0.4.604
```

Ou pela interface: **Actions > Cross-Platform Build OpenRSAT > Run workflow**,
selecionando a tag desejada quando disponível. Nesse caso a validação de versão
continua sendo aplicada porque a referência é uma tag `v*`.

---

## Solução de problemas comuns

### `Tag vX.Y.Z does not match sources/version.inc`

A tag foi criada em um commit cuja `sources/version.inc` contém outra versão (ou
o bump não foi commitado). Corrija o `version.inc`, faça o commit e recrie a tag
apontando para o commit correto:

```bash
git add sources/version.inc
git commit -m "Bump version to 0.4.604"

# remove a tag local e remota incorreta
git tag -d v0.4.604
git push origin :refs/tags/v0.4.604

# recria e envia novamente
git tag -a v0.4.604 -m "OpenRSAT 0.4.604"
git push origin v0.4.604
```

> Depois de um release já publicado, evite mover a tag. Prefira corrigir com
> uma nova versão/patch. Se precisar mesmo recriar, apague também o GitHub
> Release antigo associado à tag.

### O workflow de build não iniciou após a tag

Verifique se:

- a tag foi realmente enviada (`git ls-remote --tags origin | grep v0.4.604`);
- a tag começa com `v` (o `build.yml` só dispara para `v*`);
- as Actions do repositório estão habilitadas e com permissão de escrita;
- o job de auto-release conseguiu executar `gh workflow run build.yml` (requer
  `actions: write`, já declarado no workflow, mas a configuração do repositório
  precisa permitir).

Para disparar manualmente:

```bash
gh workflow run build.yml --ref v0.4.604
```

### O release foi criado, mas falta o `.msi` do Windows

Isso é esperado quando o build ou o empacotamento Windows falhou, pois
`win64` e `package-windows` usam `continue-on-error: true` para não bloquear o
release Linux. Verifique os logs dos jobs Windows (`win64` e
`package-windows`) na aba Actions e, se necessário, corrija e publique uma nova
versão.

### O release não aparece no GitHub

O job `release` só roda para tags `v*` e depende de `build`, `package-linux`
e `package-windows`. Confirme se esses jobs passaram e se o workflow tem
permissão `contents: write` (já declarada em `build.yml`).

A tag é criada imediatamente pelo `auto-release.yml`, mas o GitHub Release só é
publicado ao final do `build.yml` (normalmente entre 6 e 8 minutos após o push,
pois inclui instalação do FPC/Lazarus, compilação e empacotamento). Enquanto a
execução estiver `in_progress`, o release ainda não existe. Acompanhe com:

```bash
gh run list --workflow=build.yml --limit 5
gh run watch
```

### O release "Latest" aponta para uma versão antiga

O job `release` só marca `make_latest=true` quando a tag compilada é a maior
tag `v*` existente (`git tag --list 'v*' --sort=-v:refname`). Assim, se o build
de uma tag antiga terminar depois de um build mais novo, ele é publicado, mas
não sobrescreve o "Latest" do GitHub. Se o "Latest" ficar incorreto após uma
mudança de tag manual, rode:

```bash
gh release edit v0.4.604 --latest
```

---

## Checklist rápido de release manual

- [ ] Branch `main` sincronizado com `origin/main`.
- [ ] Alterações da release commitadas (incluindo testes/ajustes necessários).
- [ ] `sources/version.inc` atualizado para `X.Y.Z`.
- [ ] Commit incluindo `sources/version.inc`.
- [ ] Tag anotada `vX.Y.Z` criada no commit correto.
- [ ] `git push --atomic origin main vX.Y.Z` executado.
- [ ] Workflow **Cross-Platform Build OpenRSAT** concluído com sucesso.
- [ ] GitHub Release `OpenRSAT vX.Y.Z` publicado com binários e `SHA256SUMS`.
