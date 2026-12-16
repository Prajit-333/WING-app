from datetime import datetime
from uuid import UUID

from pydantic import Field, field_serializer, field_validator

from app.schemas.common import APIModel
from app.utils.time import to_iso8601


class MessageCreate(APIModel):
    content: str = Field(min_length=1, max_length=1000)

    @field_validator("content")
    @classmethod
    def strip_content(cls, value: str) -> str:
        stripped = value.strip()
        if not stripped:
            raise ValueError("Message content cannot be empty")
        return stripped


class CaregiverMessageData(APIModel):
    id: UUID
    patient_id: UUID
    sender_id: UUID | None = None
    sender_name: str
    content: str
    is_read: bool
    created_at: datetime
    read_at: datetime | None = None

    @field_serializer("created_at")
    def serialize_created_at(self, value: datetime) -> str:
        return to_iso8601(value)

    @field_serializer("read_at")
    def serialize_read_at(self, value: datetime | None) -> str | None:
        return to_iso8601(value) if value is not None else None
