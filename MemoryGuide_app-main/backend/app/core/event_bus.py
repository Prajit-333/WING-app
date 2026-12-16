from __future__ import annotations

import asyncio
import json
from collections import defaultdict
from dataclasses import dataclass
from threading import Lock
from typing import Any
from uuid import UUID

from app.utils.time import to_iso8601, utcnow


@dataclass(frozen=True)
class PatientEvent:
    event_type: str
    patient_id: str
    payload: dict[str, Any]
    timestamp: str

    def to_sse(self) -> str:
        body = json.dumps(
            {
                "event": self.event_type,
                "patient_id": self.patient_id,
                "payload": self.payload,
                "timestamp": self.timestamp,
            }
        )
        return f"event: {self.event_type}\ndata: {body}\n\n"


class PatientEventBus:
    """Thread-safe in-process pub/sub bus for instant SSE updates per patient."""

    def __init__(self) -> None:
        self._lock = Lock()
        self._subscribers: dict[str, list[tuple[asyncio.AbstractEventLoop, asyncio.Queue[PatientEvent]]]] = defaultdict(list)

    def subscribe(self, patient_id: UUID | str) -> tuple[asyncio.AbstractEventLoop, asyncio.Queue[PatientEvent]]:
        loop = asyncio.get_running_loop()
        queue: asyncio.Queue[PatientEvent] = asyncio.Queue(maxsize=100)
        key = str(patient_id)
        with self._lock:
            self._subscribers[key].append((loop, queue))
        return loop, queue

    def unsubscribe(
        self,
        patient_id: UUID | str,
        subscriber: tuple[asyncio.AbstractEventLoop, asyncio.Queue[PatientEvent]],
    ) -> None:
        key = str(patient_id)
        with self._lock:
            subs = self._subscribers.get(key)
            if not subs:
                return
            if subscriber in subs:
                subs.remove(subscriber)
            if not subs:
                self._subscribers.pop(key, None)

    def publish(
        self,
        patient_id: UUID | str,
        event_type: str,
        payload: dict[str, Any] | None = None,
    ) -> None:
        key = str(patient_id)
        with self._lock:
            subs = list(self._subscribers.get(key, ()))
        if not subs:
            return

        event = PatientEvent(
            event_type=event_type,
            patient_id=key,
            payload=payload or {},
            timestamp=to_iso8601(utcnow()),
        )
        for loop, queue in subs:
            if loop.is_closed():
                continue
            try:
                loop.call_soon_threadsafe(self._enqueue_drop_oldest, queue, event)
            except RuntimeError:
                pass

    @staticmethod
    def _enqueue_drop_oldest(queue: asyncio.Queue[PatientEvent], event: PatientEvent) -> None:
        if queue.full():
            try:
                queue.get_nowait()
            except asyncio.QueueEmpty:
                pass
        try:
            queue.put_nowait(event)
        except asyncio.QueueFull:
            pass


event_bus = PatientEventBus()
