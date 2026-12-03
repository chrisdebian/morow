import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from .database import close_pool
from .routers import auth, council_data, prow_data, stats, users, walks, ways

# Uvicorn's --log-level only covers its own loggers. Without this, our
# INFO lines (e.g. "prow-ways source=table") never reach the journal, so
# the answer sources can't be counted (option B design, section 6).
logging.basicConfig(format="%(levelname)s:     %(name)s: %(message)s")
logging.getLogger("app").setLevel(logging.INFO)


@asynccontextmanager
async def lifespan(app: FastAPI):
    yield
    await close_pool()


app = FastAPI(
    title="MOROW API",
    description=(
        "Backend API for MOROW — Maintaining Our Rights of Way. "
        "Handles walk submission, path rarity scores, community stats, "
        "and user account management. "
        "All endpoints require a MOROW JWT unless otherwise noted."
    ),
    version="0.1.0",
    lifespan=lifespan,
)

app.include_router(auth.router, prefix="/api/v1")
app.include_router(walks.router, prefix="/api/v1")
app.include_router(ways.router, prefix="/api/v1")
app.include_router(stats.router, prefix="/api/v1")
app.include_router(users.router, prefix="/api/v1")
app.include_router(council_data.router, prefix="/api/v1")
app.include_router(prow_data.router, prefix="/api/v1")


@app.get("/health", tags=["meta"])
async def health() -> dict:
    """Health check — returns 200 when the API process is running."""
    return {"status": "ok"}
