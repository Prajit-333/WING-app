from uuid import UUID

from sqlalchemy.orm import Session

from app.core.event_bus import event_bus
from app.core.exceptions import NotFoundError, ValidationAppError
from app.core.permissions import require_patient_access
from app.models.patient_settings import PatientSettings
from app.models.user import User
from app.repositories.settings_repository import SettingsRepository
from app.schemas.settings import PatientSettingsData, PatientSettingsUpdate
from app.utils.time import utcnow


class SettingsService:
    def __init__(self, db: Session) -> None:
        self.db = db
        self.settings = SettingsRepository(db)

    def get(self, actor: User, patient_id: UUID) -> PatientSettingsData:
        require_patient_access(self.db, actor, patient_id)
        row = self._get_or_404(patient_id)
        return PatientSettingsData.model_validate(row)

    def update(self, actor: User, patient_id: UUID, payload: PatientSettingsUpdate) -> PatientSettingsData:
        require_patient_access(self.db, actor, patient_id)
        row = self._get_or_404(patient_id)
        updates = payload.model_dump(exclude_unset=True)
        if not updates:
            raise ValidationAppError("No settings fields were provided")
        for key, value in updates.items():
            setattr(row, key, value)
        if row.safe_zone_enabled:
            if row.safe_zone_latitude is None or row.safe_zone_longitude is None or row.safe_zone_radius_meters is None:
                raise ValidationAppError(
                    "Safe zone coordinates and radius must be set before enabling the safe zone"
                )
        row.updated_at = utcnow()
        self.db.commit()
        self.db.refresh(row)
        data = PatientSettingsData.model_validate(row)
        from app.services.location_service import LocationService

        LocationService(self.db).reevaluate_latest_location(patient_id)
        event_bus.publish(
            patient_id,
            "settings_updated",
            {
                "safe_zone_enabled": data.safe_zone_enabled,
                "safe_zone_latitude": data.safe_zone_latitude,
                "safe_zone_longitude": data.safe_zone_longitude,
                "safe_zone_radius_meters": data.safe_zone_radius_meters,
            },
        )
        return data

    def _get_or_404(self, patient_id: UUID) -> PatientSettings:
        row = self.settings.get(patient_id)
        if row is None:
            raise NotFoundError("Patient settings not found")
        return row
