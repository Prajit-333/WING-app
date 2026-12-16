import asyncio
from uuid import UUID

from app.core.event_bus import event_bus
from tests.helpers import auth_header, linked_pair, register_user


def test_caregiver_messaging_and_read_lifecycle(client):
    pair = linked_pair(client)
    patient_id = pair["patient_id"]
    patient_token = pair["patient"]["access_token"]
    caregiver_token = pair["caregiver"]["access_token"]

    # Caregiver sends message to patient
    sent = client.post(
        f"/api/v1/patients/{patient_id}/messages",
        headers=auth_header(caregiver_token),
        json={"content": "Please stay near home, I am coming over soon."},
    )
    assert sent.status_code == 201
    msg_data = sent.json()["data"]
    assert msg_data["content"] == "Please stay near home, I am coming over soon."
    assert msg_data["is_read"] is False
    msg_id = msg_data["id"]

    # Patient lists messages
    listed = client.get(
        f"/api/v1/patients/{patient_id}/messages",
        headers=auth_header(patient_token),
    )
    assert listed.status_code == 200
    items = listed.json()["data"]
    assert len(items) == 1
    assert items[0]["id"] == msg_id

    # Patient cannot send caregiver message
    forbidden_send = client.post(
        f"/api/v1/patients/{patient_id}/messages",
        headers=auth_header(patient_token),
        json={"content": "Spoof"},
    )
    assert forbidden_send.status_code == 403

    # Patient marks message as read
    read_res = client.patch(
        f"/api/v1/messages/{msg_id}/read",
        headers=auth_header(patient_token),
    )
    assert read_res.status_code == 200
    assert read_res.json()["data"]["is_read"] is True
    assert read_res.json()["data"]["read_at"] is not None

    # Unrelated user cannot access messages
    other = register_user(client, email="stranger@example.com", role="caregiver")
    other_res = client.get(
        f"/api/v1/patients/{patient_id}/messages",
        headers=auth_header(other["access_token"]),
    )
    assert other_res.status_code == 403


def test_patient_can_list_linked_caregivers_and_landmark_description_alias(client):
    pair = linked_pair(client)
    patient_id = pair["patient_id"]
    patient_token = pair["patient"]["access_token"]
    caregiver_token = pair["caregiver"]["access_token"]

    res = client.get(
        f"/api/v1/patients/{patient_id}/caregivers",
        headers=auth_header(patient_token),
    )
    assert res.status_code == 200
    caregivers = res.json()["data"]
    assert len(caregivers) == 1
    assert caregivers[0]["email"] == pair["caregiver"]["user"]["email"]

    # Landmark creation with description alias maps to notes
    lm = client.post(
        f"/api/v1/patients/{patient_id}/landmarks",
        headers=auth_header(caregiver_token),
        json={
            "name": "Corner Bakery",
            "latitude": 12.972,
            "longitude": 77.595,
            "description": "Yellow awning on main road",
        },
    )
    assert lm.status_code == 201
    assert lm.json()["data"]["notes"] == "Yellow awning on main road"


def test_event_bus_publishes_on_settings_landmark_and_message(client):
    pair = linked_pair(client)
    patient_id = pair["patient_id"]
    caregiver_token = pair["caregiver"]["access_token"]

    async def _run() -> list[str]:
        sub = event_bus.subscribe(UUID(patient_id))
        _, queue = sub
        try:
            res1 = client.put(
                f"/api/v1/patients/{patient_id}/settings",
                headers=auth_header(caregiver_token),
                json={
                    "safe_zone_enabled": True,
                    "safe_zone_latitude": 12.97,
                    "safe_zone_longitude": 77.59,
                    "safe_zone_radius_meters": 250,
                },
            )
            assert res1.status_code == 200

            res2 = client.post(
                f"/api/v1/patients/{patient_id}/landmarks",
                headers=auth_header(caregiver_token),
                json={"name": "Park", "latitude": 12.971, "longitude": 77.591},
            )
            assert res2.status_code == 201

            res3 = client.post(
                f"/api/v1/patients/{patient_id}/messages",
                headers=auth_header(caregiver_token),
                json={"content": "Tea at 4pm"},
            )
            assert res3.status_code == 201

            # Allow loop callbacks scheduled via call_soon_threadsafe to run
            await asyncio.sleep(0.05)
            events: list[str] = []
            while not queue.empty():
                events.append(queue.get_nowait().event_type)
            return events
        finally:
            event_bus.unsubscribe(UUID(patient_id), sub)

    captured = asyncio.run(_run())
    assert "settings_updated" in captured
    assert "landmarks_updated" in captured
    assert "message_received" in captured


def test_settings_update_reevaluates_latest_location_and_triggers_exit_alert(client):
    pair = linked_pair(client)
    patient_id = pair["patient_id"]
    patient_token = pair["patient"]["access_token"]
    caregiver_token = pair["caregiver"]["access_token"]

    # Patient records their current location at (12.97, 77.59) before safe zone is set
    loc_res = client.post(
        f"/api/v1/patients/{patient_id}/locations",
        headers=auth_header(patient_token),
        json={"latitude": 12.97, "longitude": 77.59, "accuracy_meters": 5.0},
    )
    assert loc_res.status_code == 201

    # Caregiver configures safe zone centered elsewhere (13.05, 77.65)
    settings_res = client.put(
        f"/api/v1/patients/{patient_id}/settings",
        headers=auth_header(caregiver_token),
        json={
            "safe_zone_enabled": True,
            "safe_zone_latitude": 13.05,
            "safe_zone_longitude": 77.65,
            "safe_zone_radius_meters": 200,
            "geofence_alerts_enabled": True,
        },
    )
    assert settings_res.status_code == 200

    # Status immediately shows outside safe zone, and geofence_exit alert is created
    status_res = client.get(
        f"/api/v1/patients/{patient_id}/status",
        headers=auth_header(caregiver_token),
    )
    assert status_res.status_code == 200
    assert status_res.json()["data"]["inside_safe_zone"] is False

    alerts_res = client.get(
        f"/api/v1/patients/{patient_id}/alerts",
        headers=auth_header(caregiver_token),
    )
    assert alerts_res.status_code == 200
    assert any(a["alert_type"] == "geofence_exit" and a["status"] == "open" for a in alerts_res.json()["data"]["items"])

