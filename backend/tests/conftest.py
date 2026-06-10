"""Shared test fixtures and environment setup.

Environment variables must be set before pydantic-settings reads them,
so they are set here at import time via os.environ.setdefault.
"""

import os

os.environ.setdefault(
    "DATABASE_URL", "postgresql://morow:morow@localhost:5432/morow_test"
)
os.environ.setdefault("OSM_CLIENT_ID", "test_client_id")
os.environ.setdefault("OSM_CLIENT_SECRET", "test_client_secret")
os.environ.setdefault("JWT_SECRET", "test_secret_long_enough_for_hs256_algorithm_ok")

import pytest  # noqa: E402
from httpx import AsyncClient, ASGITransport  # noqa: E402

from app.main import app  # noqa: E402
from app.database import get_pool  # noqa: E402


class _FakeTransaction:
    async def __aenter__(self) -> "_FakeTransaction":
        return self

    async def __aexit__(self, *args: object) -> None:
        pass


class _FakeConn:
    """Minimal asyncpg connection stub — records execute calls."""

    def __init__(
        self,
        fetchrow_result: object = None,
        fetch_result: list | None = None,
    ) -> None:
        self.executed: list[tuple] = []
        self._fetchrow_result = fetchrow_result
        self._fetch_result: list = fetch_result if fetch_result is not None else []

    async def execute(self, query: str, *args: object) -> None:
        self.executed.append((query, args))

    async def fetchrow(self, query: str, *args: object) -> object:
        return self._fetchrow_result

    async def fetch(self, query: str, *args: object) -> list:
        return self._fetch_result

    def transaction(self) -> _FakeTransaction:
        return _FakeTransaction()


class _FakePool:
    """Minimal asyncpg pool stub that yields a _FakeConn."""

    def __init__(
        self,
        fetchrow_result: object = None,
        fetch_result: list | None = None,
    ) -> None:
        self._fetchrow_result = fetchrow_result
        self._fetch_result = fetch_result

    def acquire(self) -> "_FakeAcquireCtx":
        return _FakeAcquireCtx(self._fetchrow_result, self._fetch_result)


class _FakeAcquireCtx:
    def __init__(
        self,
        fetchrow_result: object = None,
        fetch_result: list | None = None,
    ) -> None:
        self._fetchrow_result = fetchrow_result
        self._fetch_result = fetch_result

    async def __aenter__(self) -> _FakeConn:
        return _FakeConn(self._fetchrow_result, self._fetch_result)

    async def __aexit__(self, *args: object) -> None:
        pass


@pytest.fixture(autouse=True)
def _override_pool():
    """Replace the asyncpg pool with a no-op stub for every test."""
    app.dependency_overrides[get_pool] = lambda: _FakePool()
    yield
    app.dependency_overrides.clear()


@pytest.fixture
async def client():
    """Async HTTPX test client wired to the FastAPI app."""
    async with AsyncClient(
        transport=ASGITransport(app=app), base_url="http://test"
    ) as ac:
        yield ac
