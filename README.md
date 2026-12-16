# AIP_CustomerCompanyFiles

OTRS 6 package: adds the ability to upload, delete and download files for CustomerCompany.

Пакет для OTRS 6: добавляет возможность загрузки, удаления и скачивания файлов для CustomerCompany.

---

## Возможности / Features

- Загрузка файлов к карточке CustomerCompany (в админке `AdminCustomerCompany`)
- Список загруженных файлов с размером и датой загрузки
- Скачивание файлов
- Удаление файлов
- Два режима хранения:
  - `base` - файл хранится в БД (base64) в таблице `aip_customer_company_files`
    - `disc` - файл хранится на диске, в БД только метаданные и путь
    - Ограничение максимального размера файла (по умолчанию 19 МБ)
    - Проверка `ChallengeToken` для всех операций (upload / delete / download)

    ---

    ## Требования / Requirements

    - OTRS 6.0.x
    - Права на запись в `AIP::CustomerCompanyFiles::FilesDir` (только для режима `disc`)
    - Таблица `aip_customer_company_files` в БД (создаётся при установке пакета)
    - Perl-модуль `MIME::Base64` (входит в стандартную поставку Perl, но должен быть доступен)
    ---

    ## Установка / Installation

    1. Скачайте `AIP_CustomerCompanyFiles.opm` из этого репозитория.
    2. В OTRS перейдите в **Admin → Package Manager**.
    3. Нажмите **Upload Package** и выберите `AIP_CustomerCompanyFiles.opm`.
    4. Установите пакет.
    5. Перезапустите Apache.

    > Если OTRS ругается на непроверенный пакет - включите
    > `Package::AllowNotVerifiedPackages` в SysConfig.

---

## Настройки SysConfig

После установки в SysConfig появляется группа **AIP_CustomerCompanyFiles**:

| Параметр | По умолчанию | Описание |
|---|---|---|
| `AIP::CustomerCompanyFiles::StorageType` | `base` | Где хранить файлы: `base` (в БД) или `disc` (на диске) |
| `AIP::CustomerCompanyFiles::FilesDir` | `/opt/otrs/var/tmp` | Каталог для файлов (только для `disc`) |
| `AIP::CustomerCompanyFiles::MaximumFileSize` | `19` | Максимальный размер файла, МБ |

> Для режима `disc` каталог `FilesDir` должен существовать и быть доступен
> на запись пользователю, под которым работает Apache.

---

## Схема БД

Таблица `aip_customer_company_files`:

| Колонка | Тип | Описание |
|---|---|---|
| `id` | BIGINT, PK, AUTO_INCREMENT | Идентификатор файла |
| `customer_id` | VARCHAR(250) | CustomerID компании |
| `file_name` | VARCHAR(250) | Оригинальное имя файла |
| `valid_id` | SMALLINT | ID валидности (1 = valid) |
| `file_patch` | VARCHAR(500) | Путь к файлу на диске (`disc`) или пусто (`base`) |
| `file_size` | INTEGER | Размер файла в байтах |
| `content_type` | VARCHAR(250) | MIME-тип |
| `file_content` | LONGBLOB | Содержимое файла в base64 (`base`) или NULL (`disc`) |
| `md5_hash` | VARCHAR(32) | MD5 файла |
| `create_time` | DATE | Время создания |
| `created_by` | INTEGER | UserID создателя |
| `change_time` | DATE | Время изменения |
| `changed_by` | INTEGER | UserID изменившего |

---

## Структура репозитория

```
AIP_CustomerCompanyFiles/
├── AIP_CustomerCompanyFiles.opm          # готовый установочный пакет
├── AIP_CustomerCompanyFiles.sopm         # spec-файл для сборки
├── Custom/
│   └── Kernel/
│       └── Modules/
│           └── AdminCustomerCompany.pm   # переопределяет ядро
├── Kernel/
│   ├── Language/
│   │   └── ru_CustomerCompanyFiles.pm    # переводы (ru)
│   └── Config/
│       └── Files/
│           └── XML/
│               └── AIP_CustomerCompanyFiles.xml
├── README.md
└── LICENSE
```

---

## Лицензия / License

GNU General Public License v3.0 (GPLv3). См. файл `LICENSE`.

---

## Автор / Author

Aleksei I. Popov - https://aipopov.ru/
