(() => {
  "use strict";

  const config = window.APP_CONFIG || {};
  const assetsBaseUrl = (config.ASSETS_BASE_URL || "/assets").replace(/\/+$/, "");

  const state = {
    hospitals: [],
    ambulances: [],
    hostname: "—",
  };

  const els = {
    brandLogo: document.getElementById("brand-logo"),
    refreshBtn: document.getElementById("refresh-btn"),
    alertBanner: document.getElementById("alert-banner"),
    totalIcu: document.getElementById("total-icu"),
    totalTrauma: document.getElementById("total-trauma"),
    totalAmbAvailable: document.getElementById("total-amb-available"),
    totalAmbDispatched: document.getElementById("total-amb-dispatched"),
    hospitalCount: document.getElementById("hospital-count"),
    ambulanceCount: document.getElementById("ambulance-count"),
    hospitalsTbody: document.getElementById("hospitals-tbody"),
    ambulancesTbody: document.getElementById("ambulances-tbody"),
    statusDot: document.getElementById("status-dot"),
    apiStatus: document.getElementById("api-status"),
    backendHostname: document.getElementById("backend-hostname"),
    assetsSource: document.getElementById("assets-source"),
  };

  els.brandLogo.src = `${assetsBaseUrl}/logo.svg`;
  els.assetsSource.textContent = assetsBaseUrl;

  function showAlert(message, type = "success") {
    els.alertBanner.textContent = message;
    els.alertBanner.className = `alert-banner alert-${type}`;
  }

  function clearAlert() {
    els.alertBanner.className = "alert-banner hidden";
    els.alertBanner.textContent = "";
  }

  function formatTimestamp(isoString) {
    if (!isoString) return "—";
    const date = new Date(isoString);
    if (Number.isNaN(date.getTime())) return "—";
    return date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" });
  }

  function setApiStatus(isHealthy, hostname) {
    if (isHealthy) {
      els.statusDot.className = "status-dot dot-healthy";
      els.apiStatus.textContent = "Healthy";
    } else {
      els.statusDot.className = "status-dot dot-unhealthy";
      els.apiStatus.textContent = "Unavailable";
    }
    if (hostname) {
      state.hostname = hostname;
      els.backendHostname.textContent = hostname;
    }
  }

  function renderSummary() {
    const totalIcu = state.hospitals.reduce((sum, h) => sum + Number(h.icu_beds_available || 0), 0);
    const totalTrauma = state.hospitals.reduce((sum, h) => sum + Number(h.trauma_beds_available || 0), 0);
    const availableAmbs = state.ambulances.filter((a) => a.status === "AVAILABLE").length;
    const dispatchedAmbs = state.ambulances.filter((a) => a.status === "DISPATCHED").length;

    els.totalIcu.textContent = String(totalIcu);
    els.totalTrauma.textContent = String(totalTrauma);
    els.totalAmbAvailable.textContent = String(availableAmbs);
    els.totalAmbDispatched.textContent = String(dispatchedAmbs);
    els.hospitalCount.textContent = `${state.hospitals.length} hospitals`;
    els.ambulanceCount.textContent = `${state.ambulances.length} units`;
  }

  function renderHospitals() {
    els.hospitalsTbody.innerHTML = "";

    if (state.hospitals.length === 0) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 7;
      td.className = "empty-cell";
      td.textContent = "No hospitals found.";
      tr.appendChild(td);
      els.hospitalsTbody.appendChild(tr);
      return;
    }

    for (const hospital of state.hospitals) {
      const tr = document.createElement("tr");

      const nameTd = document.createElement("td");
      const nameStrong = document.createElement("strong");
      nameStrong.textContent = hospital.name;
      nameTd.appendChild(nameStrong);

      const districtTd = document.createElement("td");
      districtTd.textContent = hospital.district;

      const icuTd = document.createElement("td");
      const icuSpan = document.createElement("span");
      icuSpan.textContent = hospital.icu_beds_available === 0 ? "0 (FULL)" : String(hospital.icu_beds_available);
      if (hospital.icu_beds_available === 0) {
        icuSpan.className = "icu-zero";
      }
      icuTd.appendChild(icuSpan);

      const traumaTd = document.createElement("td");
      traumaTd.textContent = String(hospital.trauma_beds_available);

      const waitTd = document.createElement("td");
      waitTd.textContent = `${hospital.er_wait_minutes} min`;

      const updatedTd = document.createElement("td");
      updatedTd.className = "mono";
      updatedTd.textContent = formatTimestamp(hospital.updated_at);

      const controlTd = document.createElement("td");
      const group = document.createElement("div");
      group.className = "control-group";

      const minusBtn = document.createElement("button");
      minusBtn.type = "button";
      minusBtn.className = "btn btn-minus";
      minusBtn.textContent = "-1 ICU Bed";
      minusBtn.disabled = hospital.icu_beds_available <= 0;
      minusBtn.addEventListener("click", () => updateIcuBeds(hospital, -1));

      const plusBtn = document.createElement("button");
      plusBtn.type = "button";
      plusBtn.className = "btn btn-plus";
      plusBtn.textContent = "+1 ICU Bed";
      plusBtn.addEventListener("click", () => updateIcuBeds(hospital, 1));

      group.appendChild(minusBtn);
      group.appendChild(plusBtn);
      controlTd.appendChild(group);

      tr.appendChild(nameTd);
      tr.appendChild(districtTd);
      tr.appendChild(icuTd);
      tr.appendChild(traumaTd);
      tr.appendChild(waitTd);
      tr.appendChild(updatedTd);
      tr.appendChild(controlTd);

      els.hospitalsTbody.appendChild(tr);
    }
  }

  function renderAmbulances() {
    els.ambulancesTbody.innerHTML = "";

    if (state.ambulances.length === 0) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 6;
      td.className = "empty-cell";
      td.textContent = "No ambulances found.";
      tr.appendChild(td);
      els.ambulancesTbody.appendChild(tr);
      return;
    }

    for (const amb of state.ambulances) {
      const tr = document.createElement("tr");

      const unitTd = document.createElement("td");
      const unitWrap = document.createElement("div");
      unitWrap.className = "unit-cell";
      const img = document.createElement("img");
      img.src = `${assetsBaseUrl}/ambulance-badge.svg`;
      img.alt = `${amb.unit_code} icon`;
      img.className = "ambulance-icon";
      const codeSpan = document.createElement("span");
      codeSpan.textContent = amb.unit_code;
      unitWrap.appendChild(img);
      unitWrap.appendChild(codeSpan);
      unitTd.appendChild(unitWrap);

      const statusTd = document.createElement("td");
      const statusBadge = document.createElement("span");
      const normalizedStatus = String(amb.status || "AVAILABLE").toLowerCase();
      statusBadge.className = `badge badge-${normalizedStatus}`;
      statusBadge.textContent = amb.status;
      statusTd.appendChild(statusBadge);

      const gpsTd = document.createElement("td");
      gpsTd.className = "mono";
      gpsTd.textContent = `${Number(amb.latitude).toFixed(4)}, ${Number(amb.longitude).toFixed(4)}`;

      const assignedTd = document.createElement("td");
      assignedTd.textContent = amb.assigned_hospital_name || "Unassigned";

      const pingTd = document.createElement("td");
      pingTd.className = "mono";
      pingTd.textContent = formatTimestamp(amb.last_ping);

      const actionTd = document.createElement("td");
      const controls = document.createElement("div");
      controls.className = "dispatch-controls";

      const select = document.createElement("select");
      select.className = "hospital-select";
      select.setAttribute("aria-label", `Select hospital for ${amb.unit_code}`);

      for (const h of state.hospitals) {
        const opt = document.createElement("option");
        opt.value = String(h.id);
        opt.textContent = `${h.name} (ICU: ${h.icu_beds_available})`;
        if (amb.assigned_hospital_id === h.id) {
          opt.selected = true;
        }
        select.appendChild(opt);
      }

      const dispatchBtn = document.createElement("button");
      dispatchBtn.type = "button";
      dispatchBtn.className = "btn btn-primary";
      dispatchBtn.textContent = "Dispatch to Hospital";
      dispatchBtn.disabled = state.hospitals.length === 0;
      dispatchBtn.addEventListener("click", () => {
        const hospitalId = Number(select.value);
        dispatchAmbulance(amb, hospitalId);
      });

      controls.appendChild(select);
      controls.appendChild(dispatchBtn);
      actionTd.appendChild(controls);

      tr.appendChild(unitTd);
      tr.appendChild(statusTd);
      tr.appendChild(gpsTd);
      tr.appendChild(assignedTd);
      tr.appendChild(pingTd);
      tr.appendChild(actionTd);

      els.ambulancesTbody.appendChild(tr);
    }
  }

  async function updateIcuBeds(hospital, delta) {
    const nextIcu = Math.max(0, Number(hospital.icu_beds_available) + delta);
    try {
      const resp = await fetch("/api/beds/update", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          hospital_id: hospital.id,
          icu_beds_available: nextIcu,
          trauma_beds_available: hospital.trauma_beds_available,
          er_wait_minutes: hospital.er_wait_minutes,
        }),
      });
      const data = await resp.json();
      if (!resp.ok) {
        throw new Error(data.error || `HTTP ${resp.status}`);
      }
      if (data.hostname) {
        setApiStatus(true, data.hostname);
      }
      if (nextIcu === 0) {
        showAlert(
          `[CRITICAL ICU ALERT] ${hospital.name} now has 0 ICU beds available!`,
          "critical"
        );
      } else {
        showAlert(`Updated ${hospital.name}: ICU beds set to ${nextIcu}.`, "success");
      }
      await loadDashboard(false);
    } catch (err) {
      showAlert(`Failed to update ICU beds: ${err.message}`, "error");
    }
  }

  async function dispatchAmbulance(ambulance, hospitalId) {
    try {
      const resp = await fetch("/api/dispatch", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          ambulance_id: ambulance.id,
          hospital_id: hospitalId,
        }),
      });
      const data = await resp.json();
      if (!resp.ok) {
        throw new Error(data.error || `HTTP ${resp.status}`);
      }
      if (data.hostname) {
        setApiStatus(true, data.hostname);
      }
      const targetHospital = data.hospital;
      if (targetHospital.icu_beds_available === 0) {
        showAlert(
          `Dispatched ${ambulance.unit_code} to ${targetHospital.name}. [CRITICAL ICU ALERT] 0 ICU beds remaining!`,
          "critical"
        );
      } else {
        showAlert(
          `Dispatched ${ambulance.unit_code} to ${targetHospital.name} (ICU remaining: ${targetHospital.icu_beds_available}).`,
          "success"
        );
      }
      await loadDashboard(false);
    } catch (err) {
      showAlert(`Dispatch failed: ${err.message}`, "error");
    }
  }

  async function loadDashboard(shouldClearAlert = true) {
    try {
      const [healthResp, bedsResp, ambResp] = await Promise.all([
        fetch("/health"),
        fetch("/api/beds"),
        fetch("/api/ambulances"),
      ]);

      const healthData = await healthResp.json();
      if (!healthResp.ok || healthData.status !== "healthy") {
        setApiStatus(false, healthData.hostname);
        throw new Error("Backend health check reported unhealthy");
      }

      const bedsData = await bedsResp.json();
      const ambData = await ambResp.json();

      if (!bedsResp.ok) throw new Error(bedsData.error || "Failed loading beds");
      if (!ambResp.ok) throw new Error(ambData.error || "Failed loading ambulances");

      state.hospitals = bedsData.hospitals || [];
      state.ambulances = ambData.ambulances || [];

      setApiStatus(true, bedsData.hostname || healthData.hostname);
      renderSummary();
      renderHospitals();
      renderAmbulances();
      if (shouldClearAlert) clearAlert();
    } catch (err) {
      setApiStatus(false, null);
      showAlert(`Error loading dashboard data: ${err.message}`, "error");
    }
  }

  els.refreshBtn.addEventListener("click", () => loadDashboard(true));
  loadDashboard(true);
})();
