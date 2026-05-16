# LAB-01: Bootstrap Linux Environment

**Время:** ~1.5 часа
**Сложность:** beginner
**Что получишь:** настроенное dev-окружение Junior DE — productivity tools, кастомизированный shell, SSH-ключи, tmux, starship prompt, личный `~/bin/` с первым скриптом.

## Зачем это нужно

DE проводит 6+ часов в день в терминале: смотрит логи Airflow, дёргает Postgres через psql, гоняет rsync на staging, отлаживает упавшие taskInstances. Если у тебя из коробки `bash` без алиасов, без истории, без поиска по ней, без `rg`/`fd`/`jq` — ты теряешь часы на навигацию и набор. Эта лаба ставит фундамент. Ниже — повторяемый сценарий, который ты прогоняешь один раз и потом возвращаешься к нему через год, когда меняешь машину.

## Что будем устанавливать

| Инструмент | Зачем DE |
|---|---|
| ripgrep (rg) | `rg ERROR airflow.log` — на порядок быстрее `grep -r` |
| fd | альтернатива `find`, понятный синтаксис |
| fzf | fuzzy-finder для истории, файлов, git branches |
| jq | JSON парсинг (DAG-конфиги, REST API, k8s manifests) |
| bat | `cat` с подсветкой синтаксиса для конфигов |
| tmux | persistent сессии на staging-серверах |
| htop | мониторинг CPU/RAM на worker-нодах |
| starship | prompt с git-status, exit-code, длительностью команды |

## Шаги

### 1. Запустить установщик

```bash
cd labs/LAB-01-bootstrap-environment
bash install.sh
```

Скрипт сам определит твою OS (macOS -> brew, Linux -> apt) и установит всё. Идемпотентный — запускай хоть 10 раз.

### 2. Добавить DE-aliases и `~/bin` в shell-конфиг

Открой `~/.bashrc` (Linux) или `~/.zshrc` (macOS) и добавь содержимое из `templates/.bashrc.snippet`:

```bash
# macOS (zsh по умолчанию):
cat templates/.bashrc.snippet >> ~/.zshrc

# Linux (bash):
cat templates/.bashrc.snippet >> ~/.bashrc
```

В snippet уже есть:
- `alias ll='ls -laF'`, `alias gs='git status'`, `alias dc='docker compose'`
- `alias logs='journalctl -u'` (Linux)
- HISTSIZE=100000, HISTCONTROL=ignoredups:erasedups
- `export PATH="$HOME/bin:$PATH"`
- `eval "$(starship init bash)"` (или zsh)

### 3. Сгенерировать SSH-ключ ed25519

Если ключа ещё нет:

```bash
ls ~/.ssh/id_ed25519 2>/dev/null || ssh-keygen -t ed25519 -C "$(whoami)@$(hostname)" -f ~/.ssh/id_ed25519 -N ""
```

Добавь конфиг для часто используемых хостов в `~/.ssh/config`:

```
Host staging
    HostName staging.example.com
    User airflow
    IdentityFile ~/.ssh/id_ed25519
```

Теперь `ssh staging` вместо `ssh airflow@staging.example.com -i ~/.ssh/id_ed25519`.

### 4. Положить tmux-конфиг

```bash
cp templates/.tmux.conf ~/.tmux.conf
tmux source ~/.tmux.conf 2>/dev/null || true
```

Запусти `tmux new -s de` — у тебя появится сессия с понятными bindings (префикс `Ctrl-a`, mouse on, vi-mode для копирования).

### 5. Создать `~/bin/` и положить первый скрипт

```bash
mkdir -p ~/bin
cp templates/csv-quickcount.sh ~/bin/csv-quickcount
chmod +x ~/bin/csv-quickcount
```

Скрипт считает строки в CSV (минус header). Проверь:

```bash
echo -e "id,name\n1,alice\n2,bob\n3,carol" > /tmp/test.csv
csv-quickcount /tmp/test.csv
# должно вывести: 3
```

### 6. Перезагрузить shell и проверить

```bash
# Linux
source ~/.bashrc
# macOS
source ~/.zshrc

# или просто открой новое окно терминала
```

Проверь, что всё на месте:

```bash
which rg fd fzf jq bat tmux htop starship csv-quickcount
echo $PATH | tr ':' '\n' | grep "$HOME/bin"
ll
```

### 7. Запустить автоверификацию

```bash
bash verify.sh
```

Если все 8 проверок зелёные — лаба сдана.

## Чеклист

- [ ] `install.sh` отработал без ошибок
- [ ] `rg`, `fd`, `fzf`, `jq`, `bat`, `tmux`, `htop`, `starship` в `$PATH`
- [ ] `~/.bashrc` (или `.zshrc`) содержит DE-aliases и `export PATH="$HOME/bin:$PATH"`
- [ ] `~/.ssh/id_ed25519` существует
- [ ] `~/.tmux.conf` валиден (`tmux source ~/.tmux.conf` не падает)
- [ ] `~/bin/csv-quickcount` исполняемый и корректно считает строки
- [ ] `verify.sh` — все проверки прошли

## Подводные камни

- На macOS Apple Silicon brew живёт в `/opt/homebrew`, на Intel — в `/usr/local`. `install.sh` это учитывает.
- На WSL2 `apt` может ругаться на устаревший cache — `install.sh` делает `apt-get update` сам.
- Не редактируй `/etc/environment` для PATH — это для system-wide, ты ломаешь login shells. Только `~/.bashrc` / `~/.zshrc`.
- Не клади приватный SSH-ключ в git. `chmod 600 ~/.ssh/id_ed25519` (install скрипт это делает).

## Дальше

Со следующей лабы (LAB-02) ты уже работаешь в этом окружении. Возвращайся сюда, если меняешь машину.
