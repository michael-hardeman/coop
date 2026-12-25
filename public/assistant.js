(function () {
  "use strict";

  const panel = document.getElementById("assistant");
  if (!panel || !window.clippy) return;

  const log = document.getElementById("assistant-log");
  const form = document.getElementById("assistant-form");
  const input = form.elements.text;
  const token = document.querySelector('meta[name="csrf-token"]').content;
  const CHANGES = /^(create|write|delete)_unit\(/;
  const WORD_TIME = 120;

  let agent = null;
  let busy = false;

  const remember = (key, value) => sessionStorage.setItem("coop-" + key, value);
  const recall = (key) => sessionStorage.getItem("coop-" + key);

  function setOpen(open) {
    panel.hidden = !open;
    remember("assistant", open ? "open" : "closed");
    if (open) {
      log.scrollTop = log.scrollHeight;
      input.focus();
    }
  }

  function speak(text) {
    if (!agent) return;
    agent.stop();
    agent._balloon.pause();
    agent._balloon.speak(() => {}, text, false);
  }

  function tidy(text) {
    return text.replace(/[ \t]+\n/g, "\n").replace(/\*\*|__|`/g, "").trim();
  }

  function addLine(kind, text) {
    const line = document.createElement("div");
    line.className = "line line-" + kind;
    text.split(/(https:\/\/[A-Za-z0-9.\-]+(?::\d+)?(?:\/[^\s)]*)?)/).forEach((part, index) => {
      if (index % 2 === 0) {
        line.appendChild(document.createTextNode(part));
      } else {
        const link = document.createElement("a");
        link.href = part.replace(/[.,!?]+$/, "");
        link.textContent = part;
        link.target = "_blank";
        link.rel = "noopener";
        line.appendChild(link);
      }
    });
    log.appendChild(line);
    log.scrollTop = log.scrollHeight;
    return line;
  }

  function addAsk(text, detail) {
    const line = addLine("ask", text);
    if (detail) {
      const pre = document.createElement("pre");
      pre.textContent = detail;
      line.appendChild(pre);
    }
    const buttons = document.createElement("div");
    buttons.className = "ask-buttons";
    [["allow", "Allow"], ["always", "Always for this unit"], ["deny", "Deny"]].forEach(([decision, label]) => {
      const button = document.createElement("button");
      button.type = "button";
      button.textContent = label;
      button.addEventListener("click", () => {
        buttons.remove();
        line.appendChild(document.createTextNode(" → " + label));
        exchange("/assistant/answer", { decision }, "Processing");
      });
      buttons.appendChild(button);
    });
    line.appendChild(buttons);
  }

  function show(events, live) {
    let destination = null;
    let changed = false;
    let asking = false;
    let spoken = "";
    const gestures = [];
    for (const event of events) {
      switch (event.type) {
        case "user":
          addLine("user", event.text);
          break;
        case "say":
          addLine("say", tidy(event.text));
          spoken = tidy(event.text).replace(/\s+/g, " ");
          break;
        case "tool":
          addLine("tool", event.text);
          changed = changed || CHANGES.test(event.text);
          break;
        case "ask":
          addAsk(event.text, event.detail);
          asking = true;
          gestures.push("GetAttention");
          break;
        case "error":
          addLine("error", event.text);
          gestures.push("Alert");
          break;
        case "navigate":
          destination = event.text;
          break;
        case "animate":
          gestures.push(event.text);
          break;
      }
    }
    if (!live) return;
    if (agent) {
      if (spoken) speak(spoken); else agent.stop();
      gestures.forEach((gesture) => agent.play(gesture));
    }
    const pause = 2500 + spoken.split(" ").length * WORD_TIME;
    if (destination) {
      remember("assistant", "open");
      setTimeout(() => location.assign(destination), pause);
    } else if (changed && !asking) {
      setTimeout(() => location.reload(), pause);
    }
  }

  async function exchange(url, fields, animation) {
    if (busy) return;
    busy = true;
    form.elements[1].disabled = true;
    const waiting = addLine("wait", "...");
    if (agent) {
      agent.stop();
      agent.play(animation, 60000);
    }
    try {
      const answer = await fetch(url, {
        method: "POST",
        headers: { "X-CSRF-Token": token },
        body: new URLSearchParams(fields),
      });
      if (answer.status === 401) return location.assign("/login");
      if (!answer.ok) throw new Error(answer.status + " " + (await answer.text()));
      const data = await answer.json();
      waiting.remove();
      show(data.events, true);
    } catch (failure) {
      waiting.remove();
      if (agent) agent.stop();
      addLine("error", failure.message);
    } finally {
      busy = false;
      form.elements[1].disabled = false;
    }
  }

  form.addEventListener("submit", (event) => {
    event.preventDefault();
    const text = input.value.trim();
    if (!text || busy) return;
    input.value = "";
    addLine("user", text);
    exchange("/assistant", { text, page: location.pathname }, "Thinking");
  });

  document.getElementById("assistant-reset").addEventListener("click", async () => {
    await fetch("/assistant/reset", { method: "POST", headers: { "X-CSRF-Token": token } });
    log.textContent = "";
    if (agent) agent.play("EmptyTrash");
  });

  document.querySelectorAll("[data-assistant-toggle]").forEach((control) =>
    control.addEventListener("click", (event) => {
      event.preventDefault();
      setOpen(panel.hidden);
    }));

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !panel.hidden) setOpen(false);
  });

  window.addEventListener("pagehide", () => {
    const body = document.querySelector(".clippy");
    if (body) remember("position", body.style.left + "," + body.style.top);
  });

  fetch("/assistant").then((answer) => answer.json()).then((data) => show(data.events, false)).catch(() => {});

  if (recall("assistant") === "open" || location.hash === "#assistant") setOpen(true);

  clippy.load("Clippy", (loaded) => {
    agent = loaded;
    agent._balloon.WORD_SPEAK_TIME = WORD_TIME;
    agent._balloon.CLOSE_BALLOON_DELAY = 8000;
    const body = document.querySelector(".clippy");
    const place = (recall("position") || "").split(",");
    if (place.length === 2 && place[0] && place[1]) {
      body.style.left = place[0];
      body.style.top = place[1];
    } else {
      body.style.left = Math.max(0, window.innerWidth - 140) + "px";
      body.style.top = Math.max(0, window.innerHeight - 110) + "px";
    }
    if (recall("greeted")) {
      agent.show(true);
    } else {
      remember("greeted", "yes");
      agent.show();
      agent.speak("Hi! It looks like you're running a home server. Click me if you'd like help.");
    }
    let pressedAt = null;
    body.addEventListener("mousedown", (event) => { pressedAt = [event.clientX, event.clientY]; });
    body.addEventListener("click", (event) => {
      if (pressedAt && Math.abs(event.clientX - pressedAt[0]) + Math.abs(event.clientY - pressedAt[1]) < 4) {
        setOpen(panel.hidden);
      }
    });
  }, () => {}, "/static/clippy/agents/");
})();
