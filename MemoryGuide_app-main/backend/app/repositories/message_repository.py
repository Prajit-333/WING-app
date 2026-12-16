from uuid import UUID

from sqlalchemy import desc, select
from sqlalchemy.orm import Session

from app.models.caregiver_message import CaregiverMessage


class MessageRepository:
    def __init__(self, db: Session) -> None:
        self.db = db

    def get(self, message_id: UUID) -> CaregiverMessage | None:
        return self.db.get(CaregiverMessage, message_id)

    def add(self, message: CaregiverMessage) -> CaregiverMessage:
        self.db.add(message)
        return message

    def list_for_patient(self, patient_id: UUID, *, limit: int = 30) -> list[CaregiverMessage]:
        stmt = (
            select(CaregiverMessage)
            .where(CaregiverMessage.patient_id == patient_id)
            .order_by(desc(CaregiverMessage.created_at))
            .limit(limit)
        )
        return list(self.db.scalars(stmt))
