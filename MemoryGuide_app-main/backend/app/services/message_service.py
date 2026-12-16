from uuid import UUID

from sqlalchemy.orm import Session

from app.core.event_bus import event_bus
from app.core.exceptions import ForbiddenError, NotFoundError
from app.core.permissions import require_patient_access
from app.models.caregiver_message import CaregiverMessage
from app.models.user import User, UserRole
from app.repositories.message_repository import MessageRepository
from app.schemas.message import CaregiverMessageData, MessageCreate
from app.services.notification_service import NotificationService
from app.utils.time import utcnow


class MessageService:
    def __init__(self, db: Session, notifications: NotificationService | None = None) -> None:
        self.db = db
        self.messages = MessageRepository(db)
        self.notifications = notifications or NotificationService(db)

    def list_messages(self, actor: User, patient_id: UUID, *, limit: int = 30) -> list[CaregiverMessageData]:
        require_patient_access(self.db, actor, patient_id)
        rows = self.messages.list_for_patient(patient_id, limit=limit)
        return [CaregiverMessageData.model_validate(item) for item in rows]

    def send_message(self, actor: User, patient_id: UUID, payload: MessageCreate) -> CaregiverMessageData:
        require_patient_access(self.db, actor, patient_id)
        if actor.role not in {UserRole.CAREGIVER, UserRole.ADMIN}:
            raise ForbiddenError("Only caregivers can send messages to patients")

        msg = CaregiverMessage(
            patient_id=patient_id,
            sender_id=actor.id,
            sender_name=actor.full_name,
            content=payload.content,
            is_read=False,
            created_at=utcnow(),
        )
        self.messages.add(msg)
        self.db.commit()
        self.db.refresh(msg)

        try:
            self.notifications.notify_caregiver_message(msg)
        except Exception:
            pass

        data = CaregiverMessageData.model_validate(msg)
        event_bus.publish(
            patient_id,
            "message_received",
            {"message_id": str(msg.id), "sender_name": msg.sender_name},
        )
        return data

    def mark_read(self, actor: User, message_id: UUID) -> CaregiverMessageData:
        msg = self.messages.get(message_id)
        if msg is None:
            raise NotFoundError("Message not found")
        require_patient_access(self.db, actor, msg.patient_id)
        if actor.role == UserRole.CAREGIVER:
            raise ForbiddenError("Only the patient can mark a message as read")

        if not msg.is_read:
            msg.is_read = True
            msg.read_at = utcnow()
            self.db.commit()
            self.db.refresh(msg)
            event_bus.publish(
                msg.patient_id,
                "message_read",
                {"message_id": str(msg.id)},
            )
        return CaregiverMessageData.model_validate(msg)
