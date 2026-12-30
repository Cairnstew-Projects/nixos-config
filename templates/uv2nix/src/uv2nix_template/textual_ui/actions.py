from __future__ import annotations

from typing import Protocol, cast


class _App(Protocol):
    def log(self, msg: str) -> None: ...
    def pop_screen(self) -> None: ...


class _Host(Protocol):
    app: _App


class LoggingMixin:
    def log_event(self, msg: str) -> None:
        cast(_Host, self).app.log(msg)


class RefreshMixin:
    async def action_refresh(self) -> None:
        pass


class SelectionMixin:
    _selected: str | None = None

    @property
    def selected(self) -> str | None:
        return self._selected

    async def action_select(self) -> None:
        pass


class NavigationMixin:
    async def action_back(self) -> None:
        cast(_Host, self).app.pop_screen()

    async def action_forward(self) -> None:
        pass
