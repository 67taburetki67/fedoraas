# Arch Linux (экспериментальная поддержка)

Это эксперимент: основной и проверенный дистрибутив здесь Fedora. На живой системе с Arch райс **никто не запускал**: CI проверяет только, что пакеты находятся и установщик проходит в контейнере. Как выглядит и работает сам сеанс, неизвестно. Гарантий нет.

## Установка

```bash
git clone https://github.com/67taburetki67/fedoraas.git
cd fedoraas
./install.sh --dry-run   # посмотреть план
./install.sh
```

Запуск из консоли: `start-hyprland` (или алиас `hypr` в новом терминале).

## Что иначе, чем на Fedora

- **Пакеты ставятся вместе с полным обновлением системы** (`pacman -Syu`): частичное обновление на Arch ломает систему. Если обновилось ядро, перезагрузись.
- **Из AUR установщик ничего не ставит.** Курсор Bibata (`bibata-cursor-theme-bin`) и саундпад PWSP поставь сам, если нужны. Для саундпада после этого запусти `./install.sh --extras soundpad`.
- **Службы не включаются сами.** Wi-Fi в панели работает через NetworkManager, Bluetooth через службу `bluetooth`:
  `sudo systemctl enable --now NetworkManager bluetooth`. NetworkManager не включай, если сеть уже настроена чем-то другим.
- **Steam** лежит в репозитории `multilib`: включи его в `/etc/pacman.conf`.
- **Драйвер видеокарты установщик не ставит**, как и на Fedora. `docs/laptop.md` написан про Fedora.
- Агент polkit: `hyprpolkitagent` (если другого ещё нет).

## Если что-то сломалось

`rice doctor`, `rice logs quickshell`, `rice report`. Откат настроек: `./uninstall.sh` (пакеты не удаляет и обновление системы не откатывает).
