package Kernel::Language::ru_CustomerCompanyFiles;

use strict;
use warnings;
use utf8;

no warnings 'redefine';

sub Data {
    my $Self = shift;

    $Self->{Translation}->{'Select where customer company files are stored.'} = 'Выберите место хранения файлов - в базе данных или на диске.';
    $Self->{Translation}->{'Folder for stored files if StorageType eq DISC.'} = 'Папка для хранения файлов, если местом хранения выбран ДИСК';
    $Self->{Translation}->{'Maximum file size (MB).'} = 'Максимальный размер файла (в мегабайтах).';
    $Self->{Translation}->{'File upload'} = 'Загрузка файла';
    $Self->{Translation}->{'File too large. Adjust AIP::CustomerCompanyFiles::MaximumFileSize to avoid errors.'} = 'Файл слишком большой. Измените AIP::CustomerCompanyFiles::MaximumFileSize, чтобы избежать ошибок';
    $Self->{Translation}->{'CustomerCompany Files'} = 'Файлы компании-клиента';
    $Self->{Translation}->{'File name'} = 'Имя файла';
    $Self->{Translation}->{'Uploaded'} = 'Дата загрузки';
    $Self->{Translation}->{'Download'} = 'Скачать';
    $Self->{Translation}->{'Delet'} = 'Удалить';
    $Self->{Translation}->{'Delete this file?'} = 'Удалить этот файл?';
    $Self->{Translation}->{'No files uploaded.'} = 'Нет загруженных файлов';
    $Self->{Translation}->{'File upload failed. Please check the file and try again.'} = 'Загрузка не удалась. Пожалуйста проверьте файл и повторите загрузку.';
}

1;
