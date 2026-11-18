---
**date:** 2026-11-12
**author:** Cline (assisted)
**tags:** cleanup, git, vercel

## Изменения

### Проблема
Папка `.vercel/` была в репозитории (отслеживалась git), хотя это временные артефакты деплоя Vercel.

### Решение
- `.vercel/` удалён из индекса git (`git rm -r --cached`)
- `.vercel/` добавлен в `.gitignore`

### Проверка
- `git status` — `.vercel/` не отображается в изменениях