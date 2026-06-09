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


class _FakeConn:
    """Minimal asyncpg connection stub — records execute calls."""

    def __init__(self) -> None:
        self.executed: list[tuple] = []

    async def execute(self, query: str, *args) -> None:
        self.executed.append((query, args))

    async def fetchrow(self, query: str, *args):
        return None


class _FakePool:
    """Minimal asyncpg pool stub that yields a _FakeConn."""

    def acquire(self) -> "_FakeAcquireCtx":
        return _FakeAcquireCtx()


class _FakeAcquireCtx:
    async def __aenter__(self) -> _FakeConn:
        return _FakeConn()

    async def __aexit__(self, *args) -> None:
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
