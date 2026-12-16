from __future__ import annotations

import asyncio
from collections.abc import AsyncGenerator
from uuid import UUID

from fastapi import APIRouter, Depends, Request
from fastapi.responses import StreamingResponse
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.event_bus import event_bus
from app.core.permissions import require_patient_access
from app.db.session import get_db
from app.models.user import User

router = APIRouter(prefix="/patients", tags=["events"])


@router.get("/{patient_id}/events")
async def stream_patient_events(
    patient_id: UUID,
    request: Request,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> StreamingResponse:
    require_patient_access(db, current_user, patient_id)
    subscriber = event_bus.subscribe(patient_id)
    _, queue = subscriber

    async def event_generator() -> AsyncGenerator[str, None]:
        try:
            yield "event: connected\ndata: {\"status\":\"ok\"}\n\n"
            while True:
                if await request.is_disconnected():
                    break
                try:
                    event = await asyncio.wait_for(queue.get(), timeout=20.0)
                    yield event.to_sse()
                except asyncio.TimeoutError:
                    yield ": keepalive\n\n"
        finally:
            event_bus.unsubscribe(patient_id, subscriber)

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )
