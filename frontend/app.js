(function () {
  "use strict";

  const STORAGE_API_KEY = "isc_api_base_url";
  const STORAGE_CODE_KEY = "isc_upload_code";
  const MAX_BYTES = 5 * 1024 * 1024;
  const POLL_INTERVAL_MS = 2000;
  const MAX_POLL_ATTEMPTS = 30;

  const apiBaseInput = document.getElementById("apiBaseUrl");
  const uploadCodeInput = document.getElementById("uploadCode");
  const saveConfigBtn = document.getElementById("saveConfigBtn");
  const configStatus = document.getElementById("configStatus");

  const uploadForm = document.getElementById("uploadForm");
  const fileInput = document.getElementById("fileInput");
  const fileMeta = document.getElementById("fileMeta");
  const uploadBtn = document.getElementById("uploadBtn");

  const ERROR_REASON_LABELS = {
    INVALID_IMAGE_FORMAT: "Tệp không đúng định dạng ảnh JPEG hoặc PNG thực tế (đã chặn ở bước kiểm tra magic bytes).",
    INVALID_DIMENSIONS: "Kích thước ảnh nằm ngoài giới hạn cho phép (80–4096 px).",
    FILE_TOO_LARGE: "Dung lượng tệp vượt quá giới hạn tối đa 5 MiB.",
    CORRUPT_IMAGE: "Tệp ảnh bị hỏng hoặc không thể giải mã.",
    EMPTY_FILE: "Tệp tải lên rỗng.",
    PROCESSING_ERROR: "Lỗi tạm thời trong quá trình xử lý ảnh trên máy chủ.",
  };

  const uploadResult = document.getElementById("uploadResult");
  const resultImageId = document.getElementById("resultImageId");
  const resultBadge = document.getElementById("resultBadge");
  const resultMessage = document.getElementById("resultMessage");
  const resultDetails = document.getElementById("resultDetails");
  const resultTags = document.getElementById("resultTags");
  const resultPreview = document.getElementById("resultPreview");
  const resultThumb = document.getElementById("resultThumb");
  const resultOriginalLink = document.getElementById("resultOriginalLink");
  const resultDims = document.getElementById("resultDims");

  const lookupImageId = document.getElementById("lookupImageId");
  const lookupBtn = document.getElementById("lookupBtn");

  const tagSearchInput = document.getElementById("tagSearchInput");
  const searchBtn = document.getElementById("searchBtn");
  const showAllBtn = document.getElementById("showAllBtn");
  const galleryStatus = document.getElementById("galleryStatus");
  const activeTagFilter = document.getElementById("activeTagFilter");
  const galleryGrid = document.getElementById("galleryGrid");

  function getApiBaseUrl() {
    return apiBaseInput.value.trim().replace(/\/+$/, "");
  }

  function loadSessionConfig() {
    const savedApi = sessionStorage.getItem(STORAGE_API_KEY) || "";
    const savedCode = sessionStorage.getItem(STORAGE_CODE_KEY) || "";
    if (savedApi) apiBaseInput.value = savedApi;
    if (savedCode) uploadCodeInput.value = savedCode;
  }

  function saveSessionConfig() {
    const api = getApiBaseUrl();
    const code = uploadCodeInput.value.trim();
    sessionStorage.setItem(STORAGE_API_KEY, api);
    sessionStorage.setItem(STORAGE_CODE_KEY, code);
    configStatus.textContent = api
      ? "Đã lưu cấu hình vào phiên trình duyệt."
      : "Vui lòng nhập API Base URL hợp lệ.";
  }

  function setBadge(status) {
    resultBadge.textContent = status;
    resultBadge.className = "badge";
    if (status === "APPROVED") resultBadge.classList.add("approved");
    if (status === "REJECTED") resultBadge.classList.add("rejected");
    if (status === "ERROR") resultBadge.classList.add("error");
  }

  function clearResultDetails() {
    resultDetails.innerHTML = "";
    resultDetails.className = "notice-box hidden";
    resultTags.innerHTML = "";
    resultPreview.classList.add("hidden");
    resultThumb.removeAttribute("src");
    resultOriginalLink.href = "#";
    resultDims.textContent = "";
  }

  function renderNotice(kind, title, description, moderationLabels) {
    resultDetails.innerHTML = "";
    resultDetails.className = `notice-box ${kind}`;

    const heading = document.createElement("strong");
    heading.textContent = title;
    resultDetails.appendChild(heading);

    const text = document.createElement("div");
    text.textContent = description;
    resultDetails.appendChild(text);

    if (Array.isArray(moderationLabels) && moderationLabels.length > 0) {
      const list = document.createElement("ul");
      list.className = "moderation-list";
      moderationLabels.forEach((lbl) => {
        const li = document.createElement("li");
        const name = lbl && lbl.name ? lbl.name : String(lbl);
        const conf =
          lbl && typeof lbl.confidence === "number"
            ? ` (${lbl.confidence.toFixed(1)}%)`
            : "";
        li.textContent = `${name}${conf}`;
        list.appendChild(li);
      });
      resultDetails.appendChild(list);
    }
  }

  function formatApiError(status, data, fallback) {
    if (status === 401) {
      return "Mã upload demo không đúng hoặc chưa nhập (HTTP 401).";
    }
    if (status === 403) {
      return "Yêu cầu bị từ chối bởi chính sách CORS hoặc bảo mật (HTTP 403).";
    }
    if (status === 429) {
      return "Bạn gửi yêu cầu quá nhanh, vượt giới hạn tần suất API (HTTP 429). Vui lòng thử lại sau ít giây.";
    }
    return (data && data.message) || `${fallback} (HTTP ${status}).`;
  }

  function renderTagChips(container, tags) {
    container.innerHTML = "";
    (tags || []).forEach((tag) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tag-chip";
      btn.textContent = tag;
      btn.addEventListener("click", () => {
        tagSearchInput.value = tag;
        loadGallery(tag);
      });
      container.appendChild(btn);
    });
  }

  async function renderImageState(data, refreshGallery) {
    const status = data.status || "PENDING";
    uploadResult.classList.remove("hidden");
    resultImageId.textContent = data.imageId || "...";
    setBadge(status);
    clearResultDetails();

    if (status === "APPROVED") {
      resultMessage.textContent = "Ảnh đã qua kiểm duyệt và gắn nhãn thành công.";
      renderTagChips(resultTags, data.tags || []);
      if (data.thumbnailUrl) {
        resultThumb.src = data.thumbnailUrl;
        resultOriginalLink.href = data.originalUrl || data.thumbnailUrl;
        resultDims.textContent =
          data.width && data.height
            ? `Kích thước gốc: ${data.width} × ${data.height} px · Nhấn ảnh để mở bản gốc đã duyệt.`
            : "Nhấn ảnh để mở bản gốc đã duyệt.";
        resultPreview.classList.remove("hidden");
      }
      if (refreshGallery) {
        await loadGallery(tagSearchInput.value.trim());
      }
      return true;
    }

    if (status === "REJECTED") {
      const reason = data.reason || "MODERATION_BLOCKED";
      resultMessage.textContent = "Ảnh không được công bố vào thư viện.";
      renderNotice(
        "rejected",
        `Bị từ chối kiểm duyệt (${reason})`,
        "Hệ thống đã chặn ảnh này theo chính sách kiểm duyệt nội dung và không cấp URL xem ảnh gốc hoặc thumbnail.",
        data.moderationLabels || []
      );
      return true;
    }

    if (status === "ERROR") {
      const code = data.errorReason || "PROCESSING_ERROR";
      const readable = ERROR_REASON_LABELS[code] || "Đã xảy ra lỗi khi kiểm tra hoặc xử lý ảnh.";
      resultMessage.textContent = "Ảnh không được công bố do lỗi xử lý.";
      renderNotice("error", `Xử lý thất bại (${code})`, readable, []);
      return true;
    }

    return false;
  }

  async function pollImageStatus(apiBase, imageId) {
    for (let attempt = 1; attempt <= MAX_POLL_ATTEMPTS; attempt += 1) {
      const res = await fetch(`${apiBase}/images/${encodeURIComponent(imageId)}`);
      const data = await res.json();
      if (!res.ok) {
        setBadge("ERROR");
        resultMessage.textContent = formatApiError(res.status, data, "Không lấy được trạng thái ảnh");
        return;
      }

      const isFinal = await renderImageState(data, true);
      if (isFinal) return;

      resultMessage.textContent = `Đang xử lý ảnh... (lần kiểm tra ${attempt}/${MAX_POLL_ATTEMPTS})`;
      await new Promise((resolve) => setTimeout(resolve, POLL_INTERVAL_MS));
    }
    resultMessage.textContent = "Hết thời gian chờ tự động, vui lòng tra cứu lại bằng mã ảnh bên dưới.";
  }

  async function handleLookupStatus() {
    saveSessionConfig();
    const apiBase = getApiBaseUrl();
    const imageId = lookupImageId.value.trim();
    if (!apiBase) {
      alert("Vui lòng nhập API Base URL trước khi tra cứu.");
      return;
    }
    if (!imageId) {
      alert("Vui lòng nhập mã imageId cần kiểm tra.");
      return;
    }

    uploadResult.classList.remove("hidden");
    clearResultDetails();
    resultImageId.textContent = imageId;
    setBadge("PENDING");
    resultMessage.textContent = "Đang tra cứu trạng thái ảnh từ API...";

    try {
      const res = await fetch(`${apiBase}/images/${encodeURIComponent(imageId)}`);
      const data = await res.json();
      if (!res.ok) {
        setBadge("ERROR");
        resultMessage.textContent =
          res.status === 404
            ? `Không tìm thấy ảnh với mã "${imageId}" (HTTP 404).`
            : formatApiError(res.status, data, "Không tra cứu được trạng thái ảnh");
        return;
      }
      const isFinal = await renderImageState(data, false);
      if (!isFinal) {
        resultMessage.textContent = `Ảnh đang ở trạng thái ${data.status || "PENDING"}.`;
      }
    } catch (err) {
      setBadge("ERROR");
      resultMessage.textContent = `Lỗi kết nối khi tra cứu: ${err.message}`;
    }
  }

  async function handleUpload(event) {
    event.preventDefault();
    saveSessionConfig();

    const apiBase = getApiBaseUrl();
    const uploadCode = uploadCodeInput.value.trim();
    const file = fileInput.files[0];

    if (!apiBase) {
      alert("Vui lòng nhập API Base URL trước khi upload.");
      return;
    }
    if (!uploadCode) {
      alert("Vui lòng nhập mã upload demo.");
      return;
    }
    if (!file) {
      alert("Vui lòng chọn tệp ảnh JPEG hoặc PNG.");
      return;
    }
    if (!["image/jpeg", "image/png"].includes(file.type)) {
      alert("Chỉ hỗ trợ ảnh định dạng JPEG hoặc PNG.");
      return;
    }
    if (file.size <= 0 || file.size > MAX_BYTES) {
      alert("Kích thước tệp phải nằm trong khoảng 1 byte đến 5 MiB.");
      return;
    }

    uploadBtn.disabled = true;
    uploadResult.classList.remove("hidden");
    clearResultDetails();
    resultImageId.textContent = "...";
    setBadge("PENDING");
    resultMessage.textContent = "Đang xin presigned POST URL từ API Gateway...";

    try {
      const initRes = await fetch(`${apiBase}/uploads`, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Upload-Code": uploadCode,
        },
        body: JSON.stringify({ contentType: file.type }),
      });

      const initData = await initRes.json();
      if (!initRes.ok) {
        setBadge("ERROR");
        const msg = formatApiError(initRes.status, initData, "Không xin được URL upload");
        resultMessage.textContent = msg;
        renderNotice("error", `Không thể khởi tạo upload (HTTP ${initRes.status})`, msg, []);
        return;
      }

      const imageId = initData.imageId;
      resultImageId.textContent = imageId;
      lookupImageId.value = imageId;
      resultMessage.textContent = "Đang tải ảnh trực tiếp lên S3...";

      const formData = new FormData();
      Object.entries(initData.upload.fields).forEach(([k, v]) => {
        formData.append(k, v);
      });
      // Trường file bắt buộc đặt cuối cùng theo chuẩn S3 Presigned POST
      formData.append("file", file);

      const s3Res = await fetch(initData.upload.url, {
        method: "POST",
        body: formData,
      });

      if (!s3Res.ok) {
        setBadge("ERROR");
        const reason =
          s3Res.status === 403
            ? "Presigned POST đã hết hạn hoặc bị chính sách S3 từ chối (HTTP 403)."
            : s3Res.status === 400
              ? "Tệp vượt giới hạn 5 MiB hoặc không khớp điều kiện upload S3 (HTTP 400)."
              : `S3 từ chối tệp tải lên (HTTP ${s3Res.status}).`;
        resultMessage.textContent = reason;
        renderNotice("error", `Upload S3 thất bại (HTTP ${s3Res.status})`, reason, []);
        return;
      }

      resultMessage.textContent = "Đã tải lên S3, đang chờ Lambda Worker xử lý...";
      await pollImageStatus(apiBase, imageId);
    } catch (err) {
      setBadge("ERROR");
      resultMessage.textContent = `Lỗi kết nối: ${err.message}`;
      renderNotice("error", "Lỗi mạng hoặc CORS", `Không thể hoàn tất yêu cầu: ${err.message}`, []);
    } finally {
      uploadBtn.disabled = false;
    }
  }

  async function loadGallery(tag) {
    const apiBase = getApiBaseUrl();
    if (!apiBase) {
      galleryStatus.textContent = "Nhập API Base URL để tải thư viện ảnh.";
      return;
    }

    const cleanTag = (tag || "").trim().toLowerCase();
    if (cleanTag) {
      activeTagFilter.textContent = `Đang lọc tag: ${cleanTag}`;
      activeTagFilter.classList.remove("hidden");
    } else {
      activeTagFilter.textContent = "";
      activeTagFilter.classList.add("hidden");
    }

    const url = cleanTag
      ? `${apiBase}/images?tag=${encodeURIComponent(cleanTag)}`
      : `${apiBase}/images`;

    galleryStatus.textContent = cleanTag
      ? `Đang tìm ảnh theo tag "${cleanTag}"...`
      : "Đang tải thư viện ảnh đã duyệt...";

    try {
      const res = await fetch(url);
      const data = await res.json();
      if (!res.ok) {
        galleryStatus.textContent = formatApiError(res.status, data, "Không tải được danh sách ảnh");
        return;
      }

      const items = data.items || [];
      galleryGrid.innerHTML = "";
      galleryStatus.textContent = cleanTag
        ? items.length === 0
          ? `Không có ảnh đã duyệt nào khớp với tag "${cleanTag}".`
          : `Tìm thấy ${items.length} ảnh đã duyệt cho tag "${cleanTag}".`
        : items.length === 0
          ? "Chưa có ảnh đã duyệt nào trong thư viện."
          : `Hiển thị ${items.length} ảnh đã duyệt mới nhất.`;

      if (items.length === 0) {
        return;
      }

      items.forEach((item) => {
        const card = document.createElement("article");
        card.className = "gallery-item";

        const link = document.createElement("a");
        link.href = item.originalUrl || item.thumbnailUrl;
        link.target = "_blank";
        link.rel = "noopener noreferrer";

        const img = document.createElement("img");
        img.src = item.thumbnailUrl;
        img.alt = (item.tags || []).join(", ") || item.imageId;
        link.appendChild(img);

        const body = document.createElement("div");
        body.className = "gallery-item-body";

        const tagsBox = document.createElement("div");
        tagsBox.className = "tag-list";
        renderTagChips(tagsBox, item.tags || []);

        const meta = document.createElement("div");
        meta.className = "item-meta";
        meta.textContent = `ID: ${item.imageId}`;

        body.appendChild(tagsBox);
        body.appendChild(meta);
        card.appendChild(link);
        card.appendChild(body);
        galleryGrid.appendChild(card);
      });
    } catch (err) {
      galleryStatus.textContent = `Lỗi tải thư viện: ${err.message}`;
    }
  }

  fileInput.addEventListener("change", () => {
    const file = fileInput.files[0];
    if (!file) {
      fileMeta.textContent = "Chưa chọn tệp ảnh nào.";
      return;
    }
    const kb = (file.size / 1024).toFixed(1);
    fileMeta.textContent = `Đã chọn: ${file.name} (${kb} KB, ${file.type || "không rõ MIME"})`;
  });

  saveConfigBtn.addEventListener("click", () => {
    saveSessionConfig();
    loadGallery(tagSearchInput.value.trim());
  });

  uploadForm.addEventListener("submit", handleUpload);
  lookupBtn.addEventListener("click", handleLookupStatus);
  lookupImageId.addEventListener("keydown", (e) => {
    if (e.key === "Enter") {
      e.preventDefault();
      handleLookupStatus();
    }
  });
  searchBtn.addEventListener("click", () => loadGallery(tagSearchInput.value.trim()));
  tagSearchInput.addEventListener("keydown", (e) => {
    if (e.key === "Enter") {
      e.preventDefault();
      loadGallery(tagSearchInput.value.trim());
    }
  });
  showAllBtn.addEventListener("click", () => {
    tagSearchInput.value = "";
    loadGallery("");
  });

  loadSessionConfig();
  if (getApiBaseUrl()) {
    loadGallery("");
  }
})();
