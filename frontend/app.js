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

  const uploadResult = document.getElementById("uploadResult");
  const resultImageId = document.getElementById("resultImageId");
  const resultBadge = document.getElementById("resultBadge");
  const resultMessage = document.getElementById("resultMessage");
  const resultTags = document.getElementById("resultTags");
  const resultPreview = document.getElementById("resultPreview");
  const resultThumb = document.getElementById("resultThumb");
  const resultOriginalLink = document.getElementById("resultOriginalLink");

  const tagSearchInput = document.getElementById("tagSearchInput");
  const searchBtn = document.getElementById("searchBtn");
  const showAllBtn = document.getElementById("showAllBtn");
  const galleryStatus = document.getElementById("galleryStatus");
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

  async function pollImageStatus(apiBase, imageId) {
    for (let attempt = 1; attempt <= MAX_POLL_ATTEMPTS; attempt += 1) {
      const res = await fetch(`${apiBase}/images/${encodeURIComponent(imageId)}`);
      const data = await res.json();
      setBadge(data.status || "PENDING");

      if (data.status === "APPROVED") {
        resultMessage.textContent = "Ảnh đã qua kiểm duyệt và gắn nhãn thành công.";
        renderTagChips(resultTags, data.tags || []);
        if (data.thumbnailUrl) {
          resultThumb.src = data.thumbnailUrl;
          resultOriginalLink.href = data.originalUrl || data.thumbnailUrl;
          resultPreview.classList.remove("hidden");
        }
        await loadGallery(tagSearchInput.value.trim());
        return;
      }

      if (data.status === "REJECTED") {
        resultMessage.textContent = `Ảnh bị từ chối kiểm duyệt (${data.reason || "MODERATION_BLOCKED"}).`;
        return;
      }

      if (data.status === "ERROR") {
        resultMessage.textContent = `Xử lý ảnh thất bại (${data.errorReason || "PROCESSING_ERROR"}).`;
        return;
      }

      resultMessage.textContent = `Đang xử lý ảnh... (lần kiểm tra ${attempt}/${MAX_POLL_ATTEMPTS})`;
      await new Promise((resolve) => setTimeout(resolve, POLL_INTERVAL_MS));
    }
    resultMessage.textContent = "Hết thời gian chờ tự động, vui lòng kiểm tra lại trong thư viện.";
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
    resultPreview.classList.add("hidden");
    resultTags.innerHTML = "";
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
        resultMessage.textContent = initData.message || "Không xin được URL upload.";
        return;
      }

      const imageId = initData.imageId;
      resultImageId.textContent = imageId;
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
        resultMessage.textContent = `S3 từ chối tệp tải lên (HTTP ${s3Res.status}).`;
        return;
      }

      resultMessage.textContent = "Đã tải lên S3, đang chờ Lambda Worker xử lý...";
      await pollImageStatus(apiBase, imageId);
    } catch (err) {
      setBadge("ERROR");
      resultMessage.textContent = `Lỗi kết nối: ${err.message}`;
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
        galleryStatus.textContent = data.message || "Không tải được danh sách ảnh.";
        return;
      }

      const items = data.items || [];
      galleryGrid.innerHTML = "";
      galleryStatus.textContent = cleanTag
        ? `Tìm thấy ${items.length} ảnh cho tag "${cleanTag}".`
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
  searchBtn.addEventListener("click", () => loadGallery(tagSearchInput.value.trim()));
  showAllBtn.addEventListener("click", () => {
    tagSearchInput.value = "";
    loadGallery("");
  });

  loadSessionConfig();
  if (getApiBaseUrl()) {
    loadGallery("");
  }
})();
