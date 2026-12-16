from uuid import UUID

from fastapi import APIRouter, Depends, Query, status
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.common import SuccessResponse
from app.schemas.message import CaregiverMessageData, MessageCreate
from app.services.message_service import MessageService

router = APIRouter(tags=["messages"])


@router.get(
    "/patients/{patient_id}/messages",
    response_model=SuccessResponse[list[CaregiverMessageData]],
)
def list_messages(
    patient_id: UUID,
    limit: int = Query(30, ge=1, le=100),
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SuccessResponse[list[CaregiverMessageData]]:
    data = MessageService(db).list_messages(current_user, patient_id, limit=limit)
    return SuccessResponse(data=data, message="Messages retrieved")


@router.post(
    "/patients/{patient_id}/messages",
    status_code=status.HTTP_201_CREATED,
    response_model=SuccessResponse[CaregiverMessageData],
)
def send_message(
    patient_id: UUID,
    payload: MessageCreate,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SuccessResponse[CaregiverMessageData]:
    data = MessageService(db).send_message(current_user, patient_id, payload)
    return SuccessResponse(data=data, message="Message sent to patient")


@router.patch(
    "/messages/{message_id}/read",
    response_model=SuccessResponse[CaregiverMessageData],
)
def mark_message_read(
    message_id: UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SuccessResponse[CaregiverMessageData]:
    data = MessageService(db).mark_read(current_user, message_id)
    return SuccessResponse(data=data, message="Message marked as read")
