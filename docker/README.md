# Build image Dify Sandbox tùy chỉnh

Hướng dẫn này dùng [clean-runtime.dockerfile](clean-runtime.dockerfile) để build image Linux AMD64 với **Python 3.14.10** và **Node.js 24.24.0**. Docker biên dịch mã Go từ thư mục làm việc và tải Node.js từ trang chính thức. Bạn không cần cài Go, Python, Node.js trên máy hoặc có sẵn image sandbox cũ.

## 1. Build bằng PowerShell

Mở Docker Desktop ở chế độ Linux containers. Máy cần có Git và kết nối Internet để tải image nền và các gói phụ thuộc.

Chạy các lệnh sau trong cùng một phiên PowerShell, từ thư mục gốc của repository (nơi có `go.mod`). Nếu đang ở thư mục `docker`, chạy `Set-Location ..` trước. Dấu chấm cuối lệnh build cho phép Docker đọc mã nguồn ở thư mục gốc.

```powershell
$Image = 'scutiasia/dify-sandbox:scuti-main-1.1'
$Revision = git rev-parse HEAD

docker build --platform linux/amd64 --progress=plain `
  --file docker/clean-runtime.dockerfile `
  --build-arg "SOURCE_REVISION=$Revision" `
  --tag $Image .
```

`SOURCE_REVISION` ghi mã commit vào nhãn của image. Docker vẫn dùng các thay đổi chưa commit trên máy. Để có thể build lại đúng bản phát hành, hãy kiểm tra `git status --short` và lưu các thay đổi cần thiết vào Git trước khi build bản phát hành.

## 2. Kiểm tra image

```powershell
docker image inspect $Image --format '{{.Os}}/{{.Architecture}} {{.Id}}'
docker run --rm --entrypoint sh $Image -c 'python3 --version && node --version && python3 -m pip check'
```

Kết quả mong đợi của lệnh thứ hai là

```text
Python 3.14.10
v24.24.0
No broken requirements found.
```

## 3. Kiểm thử qua API sandbox

```powershell
& ./docker/Test-LocalRuntime.ps1 -Image $Image -ReportAll
```

[Script kiểm thử](Test-LocalRuntime.ps1) tạo container tạm, dùng một cổng ngẫu nhiên trên `127.0.0.1`, đợi Python khởi tạo xong rồi chạy 65 lượt kiểm thử với mạng bật và tắt. Script tự xóa container khi kết thúc. Tham số `-ReportAll` cho phép chạy hết các ca và báo lỗi nếu có ca thất bại.

> **Lưu ý trước khi triển khai**  
> Trong lần kiểm thử local trên AMD64 với Node.js 24.24.0, JavaScript đạt 30/30 lượt. Python có 6/35 lượt gặp `signal: bad system call` khi `enable_network=false`. Nếu workflow dùng Python ở chế độ này, hãy kiểm tra các ca lỗi trước khi triển khai. Lệnh kiểm tra phiên bản ở bước 2 chạy trực tiếp trong container nên không phát hiện được lỗi này.

## 4. Khi nâng phiên bản Node.js

1. Lấy SHA-256 từ danh sách chính thức của phiên bản cần build, ví dụ [SHASUMS256.txt của v24.24.0](https://nodejs.org/dist/v24.24.0/SHASUMS256.txt). Chọn hai file `linux-x64.tar.xz` và `linux-arm64.tar.xz`.
2. Trong [clean-runtime.dockerfile](clean-runtime.dockerfile), cập nhật đường dẫn checksum, URL tải, hai giá trị `node_sha` và phiên bản trong điều kiện kiểm tra `process.version`. Nhánh `amd64` dùng checksum của `x64`.
3. Trong [Test-LocalRuntime.ps1](Test-LocalRuntime.ps1), cập nhật tag mặc định và giá trị `expected` của ca kiểm tra `process.version`.
4. Đổi tag trong biến `$Image` ở bước 1, build lại và chạy cả hai bước kiểm tra. Chỉ đổi tag sẽ không đổi phiên bản Node.js bên trong image.
