from uuid import UUID

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.common import SuccessResponse
from app.schemas.relationship import LinkedCaregiverData
from app.schemas.user import PatientDetail
from app.services.relationship_service import RelationshipService

router = APIRouter(prefix="/patients", tags=["patients"])


@router.get("/{patient_id}", response_model=SuccessResponse[PatientDetail])
def get_patient(
    patient_id: UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SuccessResponse[PatientDetail]:
    data = RelationshipService(db).get_patient(current_user, patient_id)
    return SuccessResponse(data=data, message="Patient retrieved")


@router.get("/{patient_id}/caregivers", response_model=SuccessResponse[list[LinkedCaregiverData]])
def list_patient_caregivers(
    patient_id: UUID,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SuccessResponse[list[LinkedCaregiverData]]:
    data = RelationshipService(db).list_caregivers(current_user, patient_id)
    return SuccessResponse(data=data, message="Linked caregivers retrieved")
