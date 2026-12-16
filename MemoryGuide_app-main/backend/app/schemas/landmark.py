from datetime import datetime
from typing import Any
from uuid import UUID

from pydantic import Field, field_serializer, model_validator

from app.schemas.common import APIModel
from app.utils.time import to_iso8601


def _coalesce_description_to_notes(data: Any) -> Any:
    if isinstance(data, dict) and "notes" not in data and "description" in data:
        copied = dict(data)
        copied["notes"] = copied["description"]
        return copied
    return data


class LandmarkCreate(APIModel):
    name: str = Field(min_length=1, max_length=120)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    notes: str | None = Field(default=None, max_length=1000)

    @model_validator(mode="before")
    @classmethod
    def accept_description_alias(cls, data: Any) -> Any:
        return _coalesce_description_to_notes(data)


class LandmarkUpdate(APIModel):
    name: str | None = Field(default=None, min_length=1, max_length=120)
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    notes: str | None = Field(default=None, max_length=1000)

    @model_validator(mode="before")
    @classmethod
    def accept_description_alias(cls, data: Any) -> Any:
        return _coalesce_description_to_notes(data)


class LandmarkData(APIModel):
    id: UUID
    patient_id: UUID
    name: str
    latitude: float
    longitude: float
    notes: str | None = None
    created_at: datetime
    updated_at: datetime

    @field_serializer("created_at", "updated_at")
    def serialize_dt(self, value: datetime) -> str:
        return to_iso8601(value)
