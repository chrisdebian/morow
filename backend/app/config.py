from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8")

    database_url: str
    osm_client_id: str
    osm_client_secret: str
    jwt_secret: str
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 43200  # 30 days
    privacy_notice_version: int = 1
    # Configurable so a busy/unreachable overpass-api.de can be swapped for
    # another public Overpass mirror without an app release — see
    # services/overpass_service.py.
    overpass_url: str = "https://overpass-api.de/api/interpreter"
    # Tried when overpass_url is busy or failing (added 2026-10-24: it was
    # the only public mirror answering when overpass-api.de was at capacity).
    overpass_fallback_url: str = (
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter"
    )


@lru_cache
def get_settings() -> Settings:
    return Settings()
