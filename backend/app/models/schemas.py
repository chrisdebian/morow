"""Pydantic request/response models for all MOROW API endpoints."""

from datetime import datetime
from uuid import UUID

from pydantic import BaseModel

# ---------------------------------------------------------------------------
# Auth
# ---------------------------------------------------------------------------


class OsmTokenExchangeRequest(BaseModel):
    osm_access_token: str
    consent_accepted: bool
    privacy_notice_version: int


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"


# ---------------------------------------------------------------------------
# Users
# ---------------------------------------------------------------------------


class UserProfile(BaseModel):
    osm_user_id: int
    display_name: str
    joined_at: datetime
    default_activity: str
    total_points: int


# ---------------------------------------------------------------------------
# Walks
# ---------------------------------------------------------------------------


class WalkWayIn(BaseModel):
    osm_way_id: int
    distance_m: int
    designation: str


class WalkSubmitRequest(BaseModel):
    walk_id: UUID
    activity: str  # 'walking' | 'cycling' | 'horse_riding' | 'driving'
    started_at: datetime
    ended_at: datetime
    distance_m: int
    osm_trace_id: int | None = None
    ways: list[WalkWayIn]


class PointsBreakdownItem(BaseModel):
    osm_way_id: int
    points: int
    reason: str  # 'distance' | 'first_morow_walk' | 'rare_path'


class WalkSubmitResponse(BaseModel):
    walk_id: UUID
    total_points: int
    breakdown: list[PointsBreakdownItem]


# ---------------------------------------------------------------------------
# Ways
# ---------------------------------------------------------------------------


class WayStatusRequest(BaseModel):
    osm_way_ids: list[int]


class WayStatus(BaseModel):
    osm_way_id: int
    walk_count: int
    tier: str  # 'pioneer' | 'rare' | 'established'
    walked_by_me: bool


class WayStatusResponse(BaseModel):
    ways: list[WayStatus]


class WayHistoryItem(BaseModel):
    osm_way_id: int
    walk_count: int
    tier: str  # 'pioneer' | 'rare' | 'established'
    last_walked_at: datetime | None


class WaysHistoryResponse(BaseModel):
    ways: list[WayHistoryItem]


# ---------------------------------------------------------------------------
# Stats
# ---------------------------------------------------------------------------


class ActivityStats(BaseModel):
    km: float
    users: int


class CommunityStatsResponse(BaseModel):
    period: str  # e.g. '2026-06'
    total_walks: int
    total_km: float
    new_paths_first_walked: int
    active_users: int
    by_activity: dict[str, ActivityStats]


# ---------------------------------------------------------------------------
# Council data (vertical slice — Wiltshire only, see ingest_wiltshire.py)
# ---------------------------------------------------------------------------


class CouncilWay(BaseModel):
    council: str
    prow_ref: str | None
    designation: str
    geometry: list[list[list[float]]]  # paths of [lon, lat] points
    attribution: str


class CouncilWaysResponse(BaseModel):
    ways: list[CouncilWay]


class CouncilAuthoritySummary(BaseModel):
    """One row per authority — the region-download picker list's own shape,
    not full way geometry (150+ authorities' worth of full geometry would be
    far more than a picker list needs). centroid_lon/lat are the authority's
    own overall bounding-box centre, letting the client sort by proximity to
    the user without a separate per-authority location dataset.
    """

    council: str
    way_count: int
    source_updated_at: datetime | None
    centroid_lon: float
    centroid_lat: float
    # Approximate size of this authority's by-authority download, in bytes;
    # None until the server has finished working it out.
    size_bytes: int | None


class CouncilAuthoritiesResponse(BaseModel):
    authorities: list[CouncilAuthoritySummary]


class CouncilWaysByAuthorityResponse(BaseModel):
    """The actual region-download payload for one authority — full way
    geometry plus the authority-level source_updated_at once, rather than
    repeating it on every individual CouncilWay.
    """

    council: str
    source_updated_at: datetime | None
    ways: list[CouncilWay]
