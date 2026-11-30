import { createDownloadIntent, createSupportIntent, isBuild } from "./payments.js?v=2026-12-01";

const PRICE = "$1.99";

function httpsURL(value) {
  try {
    const url = new URL(value);
    return url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
}

// Release URLs exist in the page only after the server confirms a paid
// checkout. An amount never becomes a URL, HTML, or an arbitrary redirect.
export function setupDownloadFlow({ onOpen = () => {}, onSupportOpen = () => {} } = {}) {
  const dialog = document.querySelector("#download-dialog");
  const beta = document.querySelector("#beta-dialog");
  const trigger = document.querySelector("#download");
  const windowsTrigger = document.querySelector("#windows-download");
  const form = document.querySelector("#download-form");
  const feedback = document.querySelector("#download-feedback");
  const submit = document.querySelector("#download-submit");
  const windowsOptions = document.querySelector("#windows-download-options");
  const windowsHint = document.querySelector("#windows-download-hint");
  const windowsButtons = [...windowsOptions.querySelectorAll("button[data-build]")];
  const firstWindowsOption = windowsButtons[0];
  const macDetail = document.querySelector("#mac-install-detail");
  const macBetaDescription = document.querySelector("#mac-beta-description");
  const windowsBetaDescription = document.querySelector("#windows-beta-description");
  const supportForm = document.querySelector("#support-form");
  const supportAmount = document.querySelector("#support-amount");
  const supportFeedback = document.querySelector("#support-feedback");
  const attempts = new Map();
  const busyForms = new Set();
  const paid = new Map();
  let confirming = false;
  let activeTrigger = trigger;
  let betaTrigger = trigger;
  let selectedBuild = "download";

  function message(element, text) {
    element.textContent = text;
    element.hidden = !text;
  }

  async function checkout(intent, targetForm, feedbackElement) {
    if (busyForms.has(targetForm) || confirming) return;
    busyForms.add(targetForm);
    const controls = [...targetForm.querySelectorAll("button, input")];
    for (const control of controls) control.disabled = true;
    const signature = intent.context + ":" + (intent.amountCents ?? "fixed");
    if (!attempts.has(signature)) attempts.set(signature, crypto.randomUUID());
    message(feedbackElement, "Opening secure checkout…");
    try {
      const response = await fetch("/api/checkout", {
        method: "POST", headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ amountCents: intent.amountCents, context: intent.context, requestId: attempts.get(signature) }),
        signal: AbortSignal.timeout(20000),
      });
      const result = await response.json().catch(() => null);
      if (!response.ok || !result?.url) throw Error(result?.error || "Couldn’t open checkout. Please try again.");
      const url = new URL(result.url);
      if (url.protocol !== "https:" || url.hostname !== "polar.sh" || !url.pathname.startsWith("/checkout/") || url.username || url.password || url.port) throw Error("Couldn’t open secure checkout.");
      location.assign(url.href);
    } catch (error) {
      message(feedbackElement, error.name === "TimeoutError" ? "Checkout took too long. Reload to try again." : error.message);
    } finally {
      busyForms.delete(targetForm);
      for (const control of controls) control.disabled = false;
    }
  }

  // One sheet, two states: buy (checkout) and ready (paid, download links).
  function render() {
    const windows = selectedBuild !== "download";
    activeTrigger = windows ? windowsTrigger : trigger;
    windowsOptions.hidden = !windows;
    submit.hidden = windows;
    macDetail.hidden = windows;
    const ready = paid.has(windows ? "windows-x64" : "download");
    submit.textContent = ready ? "Download Snowy" : `Buy for ${PRICE}`;
    for (const button of windowsButtons)
      button.textContent = `${ready ? "Download" : "Get"} ${button.dataset.label}`;
    windowsHint.textContent = ready
      ? "Pick the installer for this PC."
      : `${PRICE} at checkout. Afterwards, both installers are ready here.`;
  }

  function download(build) {
    const url = paid.get(build);
    if (!url) return;
    const link = document.createElement("a");
    link.href = url;
    link.download = new URL(url).pathname.split("/").at(-1);
    document.body.append(link);
    link.click();
    link.remove();
    const windows = build !== "download";
    betaTrigger = windows ? windowsTrigger : trigger;
    macBetaDescription.hidden = windows;
    windowsBetaDescription.hidden = !windows;
    dialog.close();
    beta.showModal();
  }

  function openDownload(build) {
    if (dialog.open || beta.open || busyForms.has(form)) return;
    onOpen();
    selectedBuild = build;
    message(feedback, "");
    render();
    dialog.showModal();
    (build === "download" ? submit : firstWindowsOption).focus({ preventScroll: true });
  }

  trigger.addEventListener("click", () => openDownload("download"));
  windowsTrigger.addEventListener("click", (event) => {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    openDownload("windows-x64");
  });
  for (const id of ["download-close", "download-cancel"])
    document.getElementById(id).addEventListener("click", () => dialog.close());
  dialog.addEventListener("close", () => {
    if (!beta.open) activeTrigger.focus({ preventScroll: true });
  });
  beta.addEventListener("close", () => betaTrigger.focus({ preventScroll: true }));
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    if (confirming) return;
    const build = selectedBuild === "download" ? "download" : event.submitter?.dataset.build;
    if (paid.has(build)) {
      download(build);
      return;
    }
    const intent = createDownloadIntent(build);
    if (!intent.ok) {
      firstWindowsOption.focus();
      return;
    }
    selectedBuild = build;
    checkout(intent, form, feedback);
  });

  supportAmount.addEventListener("input", () => {
    supportAmount.removeAttribute("aria-invalid");
    message(supportFeedback, "");
  });
  supportForm.addEventListener("submit", (event) => {
    event.preventDefault();
    if (confirming) return;
    const intent = createSupportIntent(supportAmount.value);
    if (!intent.ok) {
      supportAmount.setAttribute("aria-invalid", "true");
      message(supportFeedback, intent.error);
      supportAmount.focus();
    } else if (intent.kind === "no-contribution") {
      message(supportFeedback, "No contribution needed. Enjoy the snow — following along means a lot.");
    } else checkout(intent, supportForm, supportFeedback);
  });

  function startMenuCheckout() {
    if (location.hash !== "#drop-some-coins" || document.prerendering) return;
    // Consume the app's entry point so Back and reload cannot start another checkout.
    history.replaceState(history.state, "", location.pathname + location.search);
    onSupportOpen();
    supportAmount.value = "4.99";
    supportForm.requestSubmit();
  }
  window.addEventListener("hashchange", startMenuCheckout);
  document.addEventListener("prerenderingchange", startMenuCheckout, { once: true });
  startMenuCheckout();

  // Return from Polar. Query parameters never prove payment: only the server's
  // status, retrieved from Polar, releases download links. A paid return keeps
  // its reference in the address, so a reload within a day still works.
  function setConfirming(value, targetForm) {
    confirming = value;
    for (const control of targetForm.querySelectorAll('button[type="submit"], input')) control.disabled = value;
  }
  async function confirmPayment(reference, support, targetForm, feedbackElement) {
    setConfirming(true, targetForm);
    message(feedbackElement, "Confirming your payment…");
    try {
      for (let i = 0; i < 5; i++) {
        const response = await fetch("/api/payment?ref=" + encodeURIComponent(reference), { cache: "no-store", signal: AbortSignal.timeout(15000) });
        const result = await response.json().catch(() => null);
        if (response.status === 404) throw Error("This checkout link has expired. Your Polar receipt has the order details.");
        if (!response.ok || !result) throw Error("We couldn’t confirm this payment. Refresh to try again.");
        if (result.status === "succeeded") {
          if (result.context === "support") {
            message(feedbackElement, "Thank you for supporting Snowy! It means a lot.");
            history.replaceState(null, "", location.pathname + location.hash);
            return;
          }
          for (const [build, url] of Object.entries(result.downloads ?? {}))
            if (isBuild(build) && httpsURL(url)) paid.set(build, url);
          if (isBuild(result.context)) selectedBuild = result.context;
          render();
          message(feedbackElement, paid.has(selectedBuild)
            ? "Thanks for buying Snowy! Your download is ready."
            : "Your payment went through, but the download didn’t load. Refresh to try again.");
          return;
        }
        if (["failed", "expired"].includes(result.status)) throw Error("This checkout didn’t complete. You can try again.");
        await new Promise((resolve) => setTimeout(resolve, 1500));
      }
      message(feedbackElement, support
        ? "Your payment is still processing. Thank you — refresh in a moment to see it confirmed."
        : "Your payment is still processing. Refresh this page in a moment to get your download.");
    } catch (error) {
      message(feedbackElement, error.name === "TimeoutError" ? "We couldn’t reach checkout. Refresh to try again." : error.message);
    } finally {
      setConfirming(false, targetForm);
    }
  }

  const returned = new URL(location.href);
  const reference = returned.searchParams.get("payment");
  if (reference || returned.searchParams.has("payment_cancelled")) {
    const target = returned.searchParams.get("for");
    const support = target === "support";
    if (support) onSupportOpen();
    else openDownload(isBuild(target) ? target : "download");
    const targetForm = support ? supportForm : form;
    const feedbackElement = support ? supportFeedback : feedback;
    if (!reference) {
      message(feedbackElement, support
        ? "Checkout cancelled. No worries — thanks for stopping by."
        : "Checkout cancelled. You can try again whenever you like.");
      history.replaceState(null, "", location.pathname + location.hash);
    } else confirmPayment(reference, support, targetForm, feedbackElement);
  }

  function openLinkedDownload() {
    if (location.hash === "#download-windows") openDownload("windows-x64");
  }
  window.addEventListener("hashchange", openLinkedDownload);
  openLinkedDownload();
}
