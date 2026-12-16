# --
# Copyright (C) 2026- Aleksei I. Popov, http://aipopov.ru/
#
# Copyright (C) 2001-2020 OTRS AG, https://otrs.com/
# --
# This software comes with ABSOLUTELY NO WARRANTY. For details, see
# the enclosed file COPYING for license information (GPL). If you
# did not receive this file, see https://www.gnu.org/licenses/gpl-3.0.txt.
# --

package Kernel::Modules::AdminCustomerCompany;

use strict;
use warnings;

use MIME::Base64 qw(encode_base64 decode_base64);

use Kernel::Language qw(Translatable);

our $ObjectManagerDisabled = 1;

use Kernel::System::VariableCheck qw(:all);

sub new {
    my ( $Type, %Param ) = @_;

    # allocate new hash for object
    my $Self = {%Param};
    bless( $Self, $Type );

    my $DynamicFieldConfigs = $Kernel::OM->Get('Kernel::System::DynamicField')->DynamicFieldListGet(
        ObjectType => 'CustomerCompany',
    );

    $Self->{DynamicFieldLookup} = { map { $_->{Name} => $_ } @{$DynamicFieldConfigs} };

    return $Self;
}

sub Run {
    my ( $Self, %Param ) = @_;

    my $ParamObject  = $Kernel::OM->Get('Kernel::System::Web::Request');
    my $ConfigObject = $Kernel::OM->Get('Kernel::Config');
    my $MainObject   = $Kernel::OM->Get('Kernel::System::Main');
    my $LogObject    = $Kernel::OM->Get('Kernel::System::Log');
    my $DBObject     = $Kernel::OM->Get('Kernel::System::DB');
    my $ValidObject  = $Kernel::OM->Get('Kernel::System::Valid');

    my $Nav               = $ParamObject->GetParam( Param => 'Nav' ) || 0;
    my $NavigationBarType = $Nav eq 'Agent' ? 'Customers' : 'Admin';
    my $Search            = $ParamObject->GetParam( Param => 'Search' );
    $Search
        ||= $ConfigObject->Get('AdminCustomerCompany::RunInitialWildcardSearch') ? '*' : '';
    my $LayoutObject          = $Kernel::OM->Get('Kernel::Output::HTML::Layout');
    my $CustomerCompanyObject = $Kernel::OM->Get('Kernel::System::CustomerCompany');

    my %GetParam;
    $GetParam{Source} = $ParamObject->GetParam( Param => 'Source' ) || 'CustomerCompany';

    my $StorageType  = $ConfigObject->Get('AIP::CustomerCompanyFiles::StorageType') || 'base';

    # ------------------------------------------------------------ #
    # change
    # ------------------------------------------------------------ #
    if ( $Self->{Subaction} eq 'Change' ) {
        my $CustomerID
            = $ParamObject->GetParam( Param => 'CustomerID' ) || $ParamObject->GetParam( Param => 'ID' ) || '';
        my $Notification = $ParamObject->GetParam( Param => 'Notification' ) || '';
        my %Data         = $CustomerCompanyObject->CustomerCompanyGet(
            CustomerID => $CustomerID,
        );
        $Data{CustomerCompanyID} = $CustomerID;
        my $Output = $LayoutObject->Header();
        $Output .= $LayoutObject->NavigationBar(
            Type => $NavigationBarType,
        );
        $Output .= $LayoutObject->Notify( Info => Translatable('Customer company updated!') )
            if ( $Notification && $Notification eq 'Update' );
        $Self->_Edit(
            Action => 'Change',
            Nav    => $Nav,
            %Data,
        );
        $Output .= $LayoutObject->Output(
            TemplateFile => 'AdminCustomerCompany',
            Data         => \%Param,
        );
        $Output .= $LayoutObject->Footer();
        return $Output;
    }

    # ------------------------------------------------------------ #
    # change action
    # ------------------------------------------------------------ #
    elsif ( $Self->{Subaction} eq 'ChangeAction' ) {

        # challenge token check for write action
        $LayoutObject->ChallengeTokenCheck();

        my $Note = '';
        my %Errors;
        $GetParam{CustomerCompanyID} = $ParamObject->GetParam( Param => 'CustomerCompanyID' );

        # Get dynamic field backend object.
        my $DynamicFieldBackendObject = $Kernel::OM->Get('Kernel::System::DynamicField::Backend');

        ENTRY:
        for my $Entry ( @{ $ConfigObject->Get( $GetParam{Source} )->{Map} } ) {

            # check dynamic fields
            if ( $Entry->[5] eq 'dynamic_field' ) {

                my $DynamicFieldConfig = $Self->{DynamicFieldLookup}->{ $Entry->[2] };

                if ( !IsHashRefWithData($DynamicFieldConfig) ) {
                    $Kernel::OM->Get('Kernel::System::Log')->Log(
                        Priority => 'error',
                        Message  => "DynamicField $Entry->[2] not found!",
                    );
                    next ENTRY;
                }

                my $ValidationResult = $DynamicFieldBackendObject->EditFieldValueValidate(
                    DynamicFieldConfig => $DynamicFieldConfig,
                    ParamObject        => $ParamObject,
                    Mandatory          => $Entry->[4],
                );

                if ( $ValidationResult->{ServerError} ) {
                    $Errors{ $Entry->[0] } = $ValidationResult;
                }
                else {

                    # generate storable value of dynamic field edit field
                    $GetParam{ $Entry->[0] } = $DynamicFieldBackendObject->EditFieldValueGet(
                        DynamicFieldConfig => $DynamicFieldConfig,
                        ParamObject        => $ParamObject,
                        LayoutObject       => $LayoutObject,
                    );
                }
            }

            # check remaining non-dynamic-field mandatory fields
            else {
                $GetParam{ $Entry->[0] } = $ParamObject->GetParam( Param => $Entry->[0] ) // '';
                if ( !$GetParam{ $Entry->[0] } && $Entry->[4] ) {
                    $Errors{ $Entry->[0] . 'Invalid' } = 'ServerError';
                }
            }
        }

        if ( !defined $GetParam{CustomerID} ) {
            $GetParam{CustomerID} = $ParamObject->GetParam( Param => 'CustomerID' ) || '';
        }

        # check for duplicate entries
        if ( $GetParam{CustomerCompanyID} ne $GetParam{CustomerID} ) {

            # get CustomerCompany list
            my %List = $CustomerCompanyObject->CustomerCompanyList(
                Search => $Param{Search},
                Valid  => 0,
            );

            # check duplicate field
            if ( %List && $List{ $GetParam{CustomerID} } ) {
                $Errors{Duplicate} = 'ServerError';
            }
        }

        # if no errors occurred
        if ( !%Errors ) {

            # update group
            my $Update = $CustomerCompanyObject->CustomerCompanyUpdate( %GetParam, UserID => $Self->{UserID} );

            if ($Update) {

                my $SetDFError;

                # set dynamic field values
                my $DynamicFieldObject = $Kernel::OM->Get('Kernel::System::DynamicField');

                ENTRY:
                for my $Entry ( @{ $ConfigObject->Get( $GetParam{Source} )->{Map} } ) {
                    next ENTRY if $Entry->[5] ne 'dynamic_field';

                    my $DynamicFieldConfig = $Self->{DynamicFieldLookup}->{ $Entry->[2] };

                    if ( !IsHashRefWithData($DynamicFieldConfig) ) {
                        $SetDFError .= $LayoutObject->Notify(
                            Info => $LayoutObject->{LanguageObject}->Translate(
                                'Dynamic field %s not found!',
                                $Entry->[2],
                            )
                        );
                        next ENTRY;
                    }

                    my $ValueSet = $DynamicFieldBackendObject->ValueSet(
                        DynamicFieldConfig => $DynamicFieldConfig,
                        ObjectName         => $GetParam{CustomerID},
                        Value              => $GetParam{ $Entry->[0] },
                        UserID             => $Self->{UserID},
                    );

                    if ( !$ValueSet ) {
                        $SetDFError
                            .= $LayoutObject->Notify(
                            Info => $LayoutObject->{LanguageObject}->Translate(
                                'Unable to set value for dynamic field %s!',
                                $Entry->[2],
                            ),
                            );
                        next ENTRY;
                    }
                }

                my $ContinueAfterSave = $ParamObject->GetParam( Param => 'ContinueAfterSave' ) || 0;

                # if set DF error exists, create notification
                if ($SetDFError) {

                    # if the user would like to continue editing the customer company, just redirect to the edit screen
                    if ( $ContinueAfterSave eq '1' ) {
                        $Self->_Edit(
                            Action => 'Change',
                            Nav    => $Nav,
                            Errors => \%Errors,
                            %GetParam,
                        );
                    }
                    else {
                        $Self->_Overview(
                            Nav    => $Nav,
                            Search => $Search,
                            %GetParam,
                        );
                    }
                    my $Output = $LayoutObject->Header();
                    $Output .= $LayoutObject->NavigationBar(
                        Type => $NavigationBarType,
                    );
                    $Output .= $LayoutObject->Notify( Info => Translatable('Customer company updated!') );
                    $Output .= $SetDFError;
                    $Output .= $LayoutObject->Output(
                        TemplateFile => 'AdminCustomerCompany',
                        Data         => \%Param,
                    );
                    $Output .= $LayoutObject->Footer();
                    return $Output;
                }

                # if the user would like to continue editing the customer company, just redirect to the edit screen
                if ( $ContinueAfterSave eq '1' ) {
                    my $CustomerID = $ParamObject->GetParam( Param => 'CustomerID' ) || '';
                    return $LayoutObject->Redirect(
                        OP =>
                            "Action=$Self->{Action};Subaction=Change;CustomerID=$CustomerID;Nav=$Nav;Notification=Update"
                    );
                }
                else {

                    # otherwise return to overview
                    return $LayoutObject->Redirect( OP => "Action=$Self->{Action};Notification=Update" );
                }
            }
        }

        # something went wrong
        my $Output = $LayoutObject->Header();
        $Output .= $LayoutObject->NavigationBar(
            Type => $NavigationBarType,
        );

        $Output .= $LayoutObject->Notify( Priority => 'Error' );

        # set notification for duplicate entry
        if ( $Errors{Duplicate} ) {
            $Output .= $LayoutObject->Notify(
                Priority => 'Error',
                Info     => $LayoutObject->{LanguageObject}->Translate(
                    'Customer Company %s already exists!',
                    $GetParam{CustomerID},
                ),
            );
        }

        $Self->_Edit(
            Action => 'Change',
            Nav    => $Nav,
            Errors => \%Errors,
            %GetParam,
        );
        $Output .= $LayoutObject->Output(
            TemplateFile => 'AdminCustomerCompany',
            Data         => \%Param,
        );
        $Output .= $LayoutObject->Footer();
        return $Output;
    }

    # ------------------------------------------------------------ #
    # add
    # ------------------------------------------------------------ #
    elsif ( $Self->{Subaction} eq 'Add' ) {
        $GetParam{Name} = $ParamObject->GetParam( Param => 'Name' );
        my $Output = $LayoutObject->Header();
        $Output .= $LayoutObject->NavigationBar(
            Type => $NavigationBarType,
        );
        $Self->_Edit(
            Action => 'Add',
            Nav    => $Nav,
            %GetParam,
        );
        $Output .= $LayoutObject->Output(
            TemplateFile => 'AdminCustomerCompany',
            Data         => \%Param,
        );
        $Output .= $LayoutObject->Footer();
        return $Output;
    }

    # ------------------------------------------------------------ #
    # add action
    # ------------------------------------------------------------ #
    elsif ( $Self->{Subaction} eq 'AddAction' ) {

        # challenge token check for write action
        $LayoutObject->ChallengeTokenCheck();

        my $Note = '';
        my %Errors;

        my $CustomerCompanyKey = $ConfigObject->Get( $GetParam{Source} )->{CustomerCompanyKey};
        my $CustomerCompanyID;

        # Get dynamic field backend object.
        my $DynamicFieldBackendObject = $Kernel::OM->Get('Kernel::System::DynamicField::Backend');

        ENTRY:
        for my $Entry ( @{ $ConfigObject->Get( $GetParam{Source} )->{Map} } ) {

            # check dynamic fields
            if ( $Entry->[5] eq 'dynamic_field' ) {

                my $DynamicFieldConfig = $Self->{DynamicFieldLookup}->{ $Entry->[2] };

                if ( !IsHashRefWithData($DynamicFieldConfig) ) {
                    $Kernel::OM->Get('Kernel::System::Log')->Log(
                        Priority => 'error',
                        Message  => "DynamicField $Entry->[2] not found!",
                    );
                    next ENTRY;
                }

                my $ValidationResult = $DynamicFieldBackendObject->EditFieldValueValidate(
                    DynamicFieldConfig => $DynamicFieldConfig,
                    ParamObject        => $ParamObject,
                    Mandatory          => $Entry->[4],
                );

                if ( $ValidationResult->{ServerError} ) {
                    $Errors{ $Entry->[0] } = $ValidationResult;
                }
                else {

                    # generate storable value of dynamic field edit field
                    $GetParam{ $Entry->[0] } = $DynamicFieldBackendObject->EditFieldValueGet(
                        DynamicFieldConfig => $DynamicFieldConfig,
                        ParamObject        => $ParamObject,
                        LayoutObject       => $LayoutObject,
                    );
                }
            }

            # check remaining non-dynamic-field mandatory fields
            else {
                $GetParam{ $Entry->[0] } = $ParamObject->GetParam( Param => $Entry->[0] ) // '';
                if ( !$GetParam{ $Entry->[0] } && $Entry->[4] ) {
                    $Errors{ $Entry->[0] . 'Invalid' } = 'ServerError';
                }
            }

            # save customer company key for checking duplicate
            if ( $Entry->[2] eq $CustomerCompanyKey ) {
                $CustomerCompanyID = $GetParam{ $Entry->[0] };
            }
        }

        # get CustomerCompany list
        my %List = $CustomerCompanyObject->CustomerCompanyList(
            Search => $Param{Search},
            Valid  => 0,
        );

        # check duplicate field
        if ( %List && $List{$CustomerCompanyID} ) {
            $Errors{Duplicate} = 'ServerError';
        }

        # if no errors occurred
        if ( !%Errors ) {

            # add company
            if (
                $CustomerCompanyObject->CustomerCompanyAdd(
                    %GetParam,
                    UserID => $Self->{UserID},
                )
                )
            {

                $Self->_Overview(
                    Nav    => $Nav,
                    Search => $Search,
                    %GetParam,
                );
                my $Output = $LayoutObject->Header();
                $Output .= $LayoutObject->NavigationBar(
                    Type => $NavigationBarType,
                );
                $Output .= $LayoutObject->Notify(
                    Info => Translatable('Customer company added!'),
                );

                # set dynamic field values
                my $DynamicFieldObject = $Kernel::OM->Get('Kernel::System::DynamicField');

                ENTRY:
                for my $Entry ( @{ $ConfigObject->Get( $GetParam{Source} )->{Map} } ) {
                    next ENTRY if $Entry->[5] ne 'dynamic_field';

                    my $DynamicFieldConfig = $Self->{DynamicFieldLookup}->{ $Entry->[2] };

                    if ( !IsHashRefWithData($DynamicFieldConfig) ) {
                        $Output .= $LayoutObject->Notify(
                            Info => $LayoutObject->{LanguageObject}->Translate(
                                'Dynamic field %s not found!',
                                $Entry->[2],
                            ),
                        );
                        next ENTRY;
                    }

                    my $ValueSet = $DynamicFieldBackendObject->ValueSet(
                        DynamicFieldConfig => $DynamicFieldConfig,
                        ObjectName         => $GetParam{CustomerID},
                        Value              => $GetParam{ $Entry->[0] },
                        UserID             => $Self->{UserID},
                    );

                    if ( !$ValueSet ) {
                        $Output
                            .= $LayoutObject->Notify(
                            Info => $LayoutObject->{LanguageObject}->Translate(
                                'Unable to set value for dynamic field %s!',
                                $Entry->[2],
                            ),
                            );
                        next ENTRY;
                    }
                }

                $Output .= $LayoutObject->Output(
                    TemplateFile => 'AdminCustomerCompany',
                    Data         => \%Param,
                );
                $Output .= $LayoutObject->Footer();
                return $Output;
            }
        }

        # something went wrong
        my $Output = $LayoutObject->Header();
        $Output .= $LayoutObject->NavigationBar(
            Type => $NavigationBarType,
        );

        $Output .= $LayoutObject->Notify( Priority => 'Error' );

        # set notification for duplicate entry
        if ( $Errors{Duplicate} ) {
            $Output .= $LayoutObject->Notify(
                Priority => 'Error',
                Info     => $LayoutObject->{LanguageObject}->Translate(
                    'Customer Company %s already exists!',
                    $CustomerCompanyID,
                ),
            );
        }

        $Self->_Edit(
            Action => 'Add',
            Nav    => $Nav,
            Errors => \%Errors,
            %GetParam,
        );
        $Output .= $LayoutObject->Output(
            TemplateFile => 'AdminCustomerCompany',
            Data         => \%Param,
        );
        $Output .= $LayoutObject->Footer();
        return $Output;
    }

    # ------------------------------------------------------------ #
    # FileUpload
    # ------------------------------------------------------------ #
    if ( $Self->{Subaction} eq 'FileUpload' ) {

        # проверяем токен
        $LayoutObject->ChallengeTokenCheck();

        my %Errors;

        my $FilesDir;
        if ( $StorageType eq 'disc' ) {

            $FilesDir = $ConfigObject->Get('AIP::CustomerCompanyFiles::FilesDir') || '/tmp';
            $FilesDir =~ s{/+$}{};

            if ( !-d $FilesDir || !-w $FilesDir ) {

                $Errors{FileUploadInvalid} = 'ServerError';

                $LogObject->Log(
                    Priority => 'error',
                    Message  => "FilesDir '$FilesDir' does not exist or is not writable",
                );
            }
        }

        my $ValidID = $ValidObject->ValidLookup(
            Valid => 'valid',
        );
        $ValidID = 3 if !$ValidID;  # если ValidID получить не удалось то временно невалид

        my $CustomerID = $ParamObject->GetParam( Param => 'CustomerID' )
            || $ParamObject->GetParam( Param => 'CustomerCompanyID' ) || '';

        my %Data = $CustomerCompanyObject->CustomerCompanyGet(
            CustomerID => $CustomerID,
        );

        if ( %Data ) {

            $Data{CustomerCompanyID} = $CustomerID;
        }
        else {

            $LogObject->Log(
                Priority => 'error',
                Message  => "Customer '$CustomerID' not found",
            );
        }

        my %FileData = $ParamObject->GetUploadAll(
            Param  => 'FileUpload'
        );

        if (
            !%Data
            || !%FileData
            || !$FileData{Content}
            || $Errors{FileUploadInvalid}
        ) {

            # файл не загрузился или пустой
            $Errors{FileUploadInvalid} = 'ServerError';
        }
        else {

            my $Filename    = $FileData{Filename} || 'file';
            my $ContentType = $FileData{ContentType} || 'application/octet-stream';
            my $Content     = $FileData{Content};

            my $Size        = length($Content);

            my $MaximumFileSize  = $ConfigObject->Get('AIP::CustomerCompanyFiles::MaximumFileSize') || 10;
            my $MaxSizeBytes     = $MaximumFileSize * 1024 * 1024;

            if ( $Size > $MaxSizeBytes ) {
                $Errors{FileSize} = 'ServerError';
            }
            else {

                my $MD5sum = $MainObject->MD5sum( String => \$Content );
                my $FilePatch = '';

                if ( $StorageType eq 'base' ) {

                    my $ContentB64 = encode_base64( $Content, '' );

                    my $Success = $DBObject->Do(
                        SQL => 'INSERT INTO aip_customer_company_files
                            (customer_id, file_name, valid_id, file_patch, file_size,
                            content_type, file_content, md5_hash,
                            create_time, created_by, change_time, changed_by)
                            VALUES
                            (?, ?, ?, ?, ?,
                            ?, ?, ?,
                            now(), ?, now(), ?)',
                        Bind => [
                            \$CustomerID, \$Filename, \$ValidID, \$FilePatch, \$Size,
                            \$ContentType, \$ContentB64, \$MD5sum,
                            \$Self->{UserID}, \$Self->{UserID}
                        ],
                    );

                    if ( !$Success ) {

                        $Errors{FileUploadInvalid} = 'ServerError';

                        $LogObject->Log(
                            Priority => 'error',
                            Message  => "Unable to insert file data into DB",
                        );

                    }
                }

                elsif ( $StorageType eq 'disc' ) {

                    my $SafeName = $Filename;
                    $SafeName =~ s{.*[\\/]}{};
                    $SafeName =~ s/[^A-Za-z0-9._-]/_/g;
                    $SafeName =~ s/^\.+//;
                    $SafeName = 'file' if !$SafeName;

                    $SafeName  = 'file_cc_' . $MD5sum . '_' . $SafeName;
                    $FilePatch = "$FilesDir/$SafeName";

                    my $Success = $MainObject->FileWrite(
                        Location => $FilePatch,
                        Content  => \$Content,
                        Mode     => 'binmode',
                    );

                    if ( !$Success ) {

                        $Errors{FileUploadInvalid} = 'ServerError';

                        $LogObject->Log(
                            Priority => 'error',
                            Message  => "Unable to write file '$FilePatch': $@",
                        );
                    }
                    else {

                        my $Success = $DBObject->Do(
                            SQL => 'INSERT INTO aip_customer_company_files
                            (customer_id, file_name, valid_id, file_patch, file_size,
                            content_type, file_content, md5_hash,
                            create_time, created_by, change_time, changed_by)
                            VALUES
                            (?, ?, ?, ?, ?,
                            ?, NULL, ?,
                            now(), ?, now(), ?)',
                            Bind => [
                            \$CustomerID, \$Filename, \$ValidID, \$FilePatch, \$Size,
                            \$ContentType, \$MD5sum,
                            \$Self->{UserID}, \$Self->{UserID}
                            ],
                        );

                        if ( !$Success ) {

                            $Errors{FileUploadInvalid} = 'ServerError';

                            unlink $FilePatch;

                            $LogObject->Log(
                                Priority => 'error',
                                Message  => "Unable to insert file metadata into DB for '$FilePatch'",
                            );
                        }
                    }
                }

            }

        }

        # на выходе 2 варианта

        # если были ошибки
        # показываем форму с сообщением
        if (%Errors) {

            $Self->_Edit(
                Action => 'Change',
                Nav    => $Nav,
                Source => $GetParam{Source},
                Errors => \%Errors,
                %Data,
            );

            my $Output = $LayoutObject->Header();

            $Output .= $LayoutObject->NavigationBar(
                Type => $NavigationBarType,
            );

            $Output .= $LayoutObject->Output(
                TemplateFile => 'AdminCustomerCompany',
                Data         => {
                    %Param,
                    %Data,
                    Source => $GetParam{Source},
                },
            );

            $Output .= $LayoutObject->Footer();
            return $Output;
        }

        # если успешная загрузка то редирект обратно на страницу
        return $LayoutObject->Redirect(
            OP => "Action=$Self->{Action};Subaction=Change;CustomerID=$CustomerID;Nav=$Nav;Notification=FileUploaded",
        );
    }

    # ------------------------------------------------------------ #
    # FileDelete
    # ------------------------------------------------------------ #
    if ( $Self->{Subaction} eq 'FileDelete' ) {

        # проверяем токен
        $LayoutObject->ChallengeTokenCheck();

        my $FileID     = $ParamObject->GetParam( Param => 'FileID' )     || '';
        my $CustomerID = $ParamObject->GetParam( Param => 'CustomerID' ) || '';
        my $Nav        = $ParamObject->GetParam( Param => 'Nav' )        || 0;

        if ( !$FileID || !$CustomerID ) {
            return $LayoutObject->ErrorScreen(
                Message => Translatable('Missing file or customer identifier.'),
            );
        }

        my $DBObject = $Kernel::OM->Get('Kernel::System::DB');

        # проверяем, есть ли такой файл и узнаём file_patch
        my $Success = $DBObject->Prepare(
            SQL => 'SELECT file_patch
            FROM aip_customer_company_files
            WHERE id = ?
            AND customer_id = ?',
            Bind => [ \$FileID, \$CustomerID ],
        );

        if ( !$Success ) {

            $Kernel::OM->Get('Kernel::System::Log')->Log(
                Priority => 'error',
                Message  => "Unable to read file metadata",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('Unable to read file metadata.'),
            );
        }

        my $FilePatch;
        my $FilePresentFlag;

        while ( my @Row = $DBObject->FetchrowArray() ) {

            $FilePatch = $Row[0];
            $FilePresentFlag = 1;
        }

        if ( !$FilePresentFlag ) {

            $Kernel::OM->Get('Kernel::System::Log')->Log(
                Priority => 'error',
                Message  => "File not found",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('File not found.'),
            );
        }

        # удаляем запись из БД
        my $Success = $DBObject->Do(
            SQL  => 'DELETE FROM aip_customer_company_files
            WHERE id = ?
            AND customer_id = ?',
            Bind => [ \$FileID, \$CustomerID ],
        );

        if ( !$Success ) {

            $Kernel::OM->Get('Kernel::System::Log')->Log(
                Priority => 'error',
                Message  => "Unable to unlink file from DB",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('Unable to delete file from DB.'),
            );
        }

        # если храним файлы на диске, то удаляем с диска
        my $FilesDir = $ConfigObject->Get('AIP::CustomerCompanyFiles::FilesDir') || '/tmp';
        $FilesDir =~ s{/+$}{};

        if (
            $FilePatch
            && -f $FilePatch
            && $StorageType
            && $StorageType eq 'disc'
            && index($FilePatch, "$FilesDir/") == 0
            && -f $FilePatch
        ) {

            if ( !unlink $FilePatch ) {

                $Kernel::OM->Get('Kernel::System::Log')->Log(
                    Priority => 'error',
                    Message  => "Unable to unlink file '$FilePatch': $!",
                );
            }
        }

        return $LayoutObject->Redirect(
            OP => "Action=$Self->{Action};Subaction=Change;CustomerID=$CustomerID;Nav=$Nav",
        );
    }


    # ------------------------------------------------------------ #
    # FileDownload
    # ------------------------------------------------------------ #
    if ( $Self->{Subaction} eq 'FileDownload' ) {

        # проверяем токен
        $LayoutObject->ChallengeTokenCheck();

        my $FileID     = $ParamObject->GetParam( Param => 'FileID' )     || '';
        my $CustomerID = $ParamObject->GetParam( Param => 'CustomerID' ) || '';

        if ( !$FileID || !$CustomerID ) {

            $LogObject->Log(
                Priority => 'error',
                Message  => "On download file missing file or customer identifier",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('Missing file or customer identifier.'),
            );
        }

        my $DBObject = $Kernel::OM->Get('Kernel::System::DB');

        my $Success = $DBObject->Prepare(
            SQL => 'SELECT file_name, content_type, file_content, file_patch
                    FROM aip_customer_company_files
                    WHERE id = ?
                    AND customer_id = ?',
            Bind => [ \$FileID, \$CustomerID ],
        );

        if ( !$Success ) {

            $LogObject->Log(
                Priority => 'error',
                Message  => "On download file unable to read file metadata",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('Unable to read file metadata.'),
            );
        }

        my @Row = $DBObject->FetchrowArray();
        if ( !@Row ) {

            $LogObject->Log(
                Priority => 'error',
                Message  => "On download file, file not found",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('File not found.'),
            );
        }

        my ( $FileName, $ContentType, $FileContent, $FilePatch ) = @Row;

        $ContentType ||= 'application/octet-stream';

        # в базе файл хранится в base64 поэтому декодируем
        if ( $StorageType eq 'base' && defined $FileContent ) {
            $FileContent = decode_base64( $FileContent );
        }

        # если хранение файлов на диске, то читаем с диска
        if (
            $FilePatch
            && $StorageType
            && $StorageType eq 'disc'
        ) {

            # небольшая проверка для безопасности
            # файл прочитается только если путь к нему находится в директории AIP::CustomerCompanyFiles::FilesDir
            my $FilesDir = $ConfigObject->Get('AIP::CustomerCompanyFiles::FilesDir') || '/tmp';
            $FilesDir =~ s{/+$}{};
            if (
                $FilePatch
                && index($FilePatch, "$FilesDir/") == 0
                && -f $FilePatch
            ) {

                my $MainObject = $Kernel::OM->Get('Kernel::System::Main');

                my $Content    = $MainObject->FileRead(
                    Location => $FilePatch,
                    Mode     => 'binmode',
                );

                $FileContent = ref $Content ? ${$Content} : $Content;

            }
        }

        if ( !defined $FileContent ) {

            $LogObject->Log(
                Priority => 'error',
                Message  => "On download file content is not available",
            );

            return $LayoutObject->ErrorScreen(
                Message => Translatable('File content is not available.'),
            );
        }


        return $LayoutObject->Attachment(
            ContentType => $ContentType,
            Content     => $FileContent,
            Filename    => $FileName,
            Type        => 'attachment',
            NoCache     => 1,
        );

    }

    # ------------------------------------------------------------
    # overview
    # ------------------------------------------------------------
    else {
        $Self->_Overview(
            Nav    => $Nav,
            Search => $Search,
            %GetParam,
        );
        my $Output       = $LayoutObject->Header();
        my $Notification = $ParamObject->GetParam( Param => 'Notification' ) || '';
        $Output .= $LayoutObject->NavigationBar(
            Type => $NavigationBarType,
        );
        $Output .= $LayoutObject->Notify( Info => Translatable('Customer company updated!') )
            if ( $Notification && $Notification eq 'Update' );

        $Output .= $LayoutObject->Output(
            TemplateFile => 'AdminCustomerCompany',
            Data         => \%Param,
        );

        $Output .= $LayoutObject->Footer();
        return $Output;
    }
}

sub _Edit {
    my ( $Self, %Param ) = @_;

    # get config object
    my $ConfigObject = $Kernel::OM->Get('Kernel::Config');

    my $LayoutObject = $Kernel::OM->Get('Kernel::Output::HTML::Layout');

    my $DateTimeObject = $Kernel::OM->Create(
        'Kernel::System::DateTime'
    );

    $LayoutObject->Block(
        Name => 'Overview',
        Data => \%Param,
    );

    $LayoutObject->Block( Name => 'ActionList' );
    $LayoutObject->Block(
        Name => 'ActionOverview',
        Data => \%Param,
    );

    $LayoutObject->Block(
        Name => 'OverviewUpdate',
        Data => \%Param,
    );

    my $UserID     = $Self->{UserID} // '0';
    my $CustomerID = $Param{CustomerID} // '';

    my $Epoch = 0;
    if ( $DateTimeObject ) {
        $Epoch = $DateTimeObject->ToEpoch();
    }

    $Param{Source} ||= 'CustomerCompany';

    my $FormID = $UserID.'_'.$CustomerID.'_'.$Epoch;

    $LayoutObject->Block(
        Name => 'OverviewFileUpload',
        Data => {
            %Param,
            Label              => 'File upload',
            FormID             => $FormID,
            CustomerCompanyID  => $CustomerID,
            Nav                => $Param{Nav} || 0,
            Source             => $Param{Source},
        },
    );


    if ( $Param{Errors} && $Param{Errors}->{FileSize} ) {
        $LayoutObject->Block(
            Name => 'FileSizeWarning',
            Data => {},
        );
    }

    if ( $Param{Errors} && $Param{Errors}->{FileUploadInvalid} ) {
        $LayoutObject->Block(
            Name => 'FileUploadInvalidWarning',
            Data => {},
        );
    }

    # тут показываем список файлов CustomerCompany
    my @Files;
    if ( $CustomerID && $CustomerID ne '' ) {

        my $DBObject = $Kernel::OM->Get('Kernel::System::DB');

        my $Success = $DBObject->Prepare(
            SQL => 'SELECT id, file_name, file_size, file_patch, content_type,
            create_time, created_by,
            valid_id
            FROM aip_customer_company_files
            WHERE customer_id = ?
            ORDER BY create_time DESC',
            Bind => [ \$CustomerID ],
        );

        if ($Success) {
            while ( my @Row = $DBObject->FetchrowArray() ) {

                push @Files, {
                    ID          => $Row[0],
                    FileName    => $Row[1],
                    FileSize    => $Row[2],
                    FilePatch   => $Row[3],
                    ContentType => $Row[4],
                    CreateTime  => $Row[5],
                    CreatedBy   => $Row[6],
                    ValidID     => $Row[7],
                };
            }
        }
    }

    $LayoutObject->Block(
        Name => 'OverviewFileList',
        Data => {
            %Param,
            Files => \@Files,
        },
    );

    if (@Files) {

        $LayoutObject->Block(
            Name => 'OverviewFileListHeader',
            Data => {
                %Param
            },
        );

        for my $File (@Files) {

            # размер переводим в строку в подходящий формат
            my $Size = $File->{FileSize} || 0;
            my $SizeStr;
            if    ( $Size >= 1024 * 1024 ) {
                $SizeStr = sprintf( '%.1f MB', $Size / ( 1024 * 1024 ) );
            }
            elsif ( $Size >= 1024 ) {
                $SizeStr = sprintf( '%.1f KB', $Size / 1024 );
            }
            else {
                $SizeStr = "$Size B";
            }

            $LayoutObject->Block(
                Name => 'OverviewFileListRow',
                Data => {
                    %Param,
                    %$File,
                    CustomerID     => $CustomerID,
                    ChallengeToken => $Self->{UserChallengeToken},
                    FileSizeHomo   => $SizeStr,
                    DownloadLink   => $LayoutObject->{Baselink}
                        . 'Action=' . $Self->{Action}
                        . ';Subaction=FileDownload'
                        . ';FileID=' . $File->{ID}
                        . ';CustomerID=' . $CustomerID
                        . ';ChallengeToken=' . $Self->{UserChallengeToken},
                },
            );
        }
    }
    else {
        # в списке нет файлов
        $LayoutObject->Block(
            Name => 'OverviewFileListEmpty',
            Data => { %Param },
        );
    }

    # send parameter ReadOnly to JS object
    $LayoutObject->AddJSData(
        Key   => 'ReadOnly',
        Value => $ConfigObject->{ $Param{Source} }->{ReadOnly},
    );

    # Get valid object.
    my $ValidObject = $Kernel::OM->Get('Kernel::System::Valid');

    $Param{'ValidOption'} = $LayoutObject->BuildSelection(
        Data       => { $ValidObject->ValidList(), },
        Name       => 'ValidID',
        Class      => 'Modernize',
        SelectedID => $Param{ValidID},
    );

    # Get needed objects.
    my $ParamObject               = $Kernel::OM->Get('Kernel::System::Web::Request');
    my $DynamicFieldBackendObject = $Kernel::OM->Get('Kernel::System::DynamicField::Backend');

    ENTRY:
    for my $Entry ( @{ $ConfigObject->Get( $Param{Source} )->{Map} } ) {
        if ( $Entry->[0] ) {

            # Handle dynamic fields
            if ( $Entry->[5] eq 'dynamic_field' ) {

                my $DynamicFieldConfig = $Self->{DynamicFieldLookup}->{ $Entry->[2] };

                next ENTRY if !IsHashRefWithData($DynamicFieldConfig);

                # Get HTML for dynamic field
                my $DynamicFieldHTML = $DynamicFieldBackendObject->EditFieldRender(
                    DynamicFieldConfig => $DynamicFieldConfig,
                    Value              => $Param{ $Entry->[0] } ? $Param{ $Entry->[0] } : undef,
                    Mandatory          => $Entry->[4],
                    LayoutObject       => $LayoutObject,
                    ParamObject        => $ParamObject,

                    # Server error, if any
                    %{ $Param{Errors}->{ $Entry->[0] } },
                );

                # skip fields for which HTML could not be retrieved
                next ENTRY if !IsHashRefWithData($DynamicFieldHTML);

                $LayoutObject->Block(
                    Name => 'PreferencesGeneric',
                    Data => {},
                );

                $LayoutObject->Block(
                    Name => 'DynamicField',
                    Data => {
                        Name  => $DynamicFieldConfig->{Name},
                        Label => $DynamicFieldHTML->{Label},
                        Field => $DynamicFieldHTML->{Field},
                    },
                );

                next ENTRY;
            }

            my $Block = 'Input';

            # build selections or input fields
            if ( $ConfigObject->Get( $Param{Source} )->{Selections}->{ $Entry->[0] } ) {
                my $OptionRequired = '';
                if ( $Entry->[4] ) {
                    $OptionRequired = 'Validate_Required';
                }

                # build ValidID string
                $Block = 'Option';
                $Param{Option} = $LayoutObject->BuildSelection(
                    Data =>
                        $ConfigObject->Get( $Param{Source} )->{Selections}
                        ->{ $Entry->[0] },
                    Name  => $Entry->[0],
                    Class => "$OptionRequired Modernize " .
                        ( $Param{Errors}->{ $Entry->[0] . 'Invalid' } || '' ),
                    Translation => 0,
                    SelectedID  => $Param{ $Entry->[0] },
                    Max         => 35,
                );

            }
            elsif ( $Entry->[0] =~ /^CustomerCompanyCountry/i ) {
                my $OptionRequired = '';
                if ( $Entry->[4] ) {
                    $OptionRequired = 'Validate_Required';
                }

                # build Country string
                my $CountryList = $Kernel::OM->Get('Kernel::System::ReferenceData')->CountryList();

                $Block = 'Option';
                $Param{Option} = $LayoutObject->BuildSelection(
                    Data         => $CountryList,
                    PossibleNone => 1,
                    Sort         => 'AlphanumericValue',
                    Name         => $Entry->[0],
                    Class        => "$OptionRequired Modernize " .
                        ( $Param{Errors}->{ $Entry->[0] . 'Invalid' } || '' ),
                    SelectedID => defined( $Param{ $Entry->[0] } ) ? $Param{ $Entry->[0] } : 1,
                );
            }
            elsif ( $Entry->[0] =~ /^ValidID/i ) {
                my $OptionRequired = '';
                if ( $Entry->[4] ) {
                    $OptionRequired = 'Validate_Required';
                }

                # build ValidID string
                $Block = 'Option';
                $Param{Option} = $LayoutObject->BuildSelection(
                    Data  => { $ValidObject->ValidList(), },
                    Name  => $Entry->[0],
                    Class => "$OptionRequired Modernize " .
                        ( $Param{Errors}->{ $Entry->[0] . 'Invalid' } || '' ),
                    SelectedID => defined( $Param{ $Entry->[0] } ) ? $Param{ $Entry->[0] } : 1,
                );
            }
            else {
                $Param{Value} = $Param{ $Entry->[0] } || '';
            }

            # show required flag
            if ( $Entry->[4] ) {
                $Param{MandatoryClass} = 'class="Mandatory"';
                $Param{StarLabel}      = '<span class="Marker">*</span>';
                $Param{RequiredClass}  = 'Validate_Required';
            }
            else {
                $Param{MandatoryClass} = '';
                $Param{StarLabel}      = '';
                $Param{RequiredClass}  = '';
            }

            # show required flag
            if ( $Entry->[7] ) {
                $Param{ReadOnlyType} = 'readonly="readonly"';
            }
            else {
                $Param{ReadOnlyType} = '';
            }

            # add form option
            if ( $Param{Type} && $Param{Type} eq 'hidden' ) {
                $Param{Preferences} .= $Param{Value};
            }
            else {
                $LayoutObject->Block(
                    Name => 'PreferencesGeneric',
                    Data => {
                        Item => $Entry->[1],
                        %Param
                    },
                );
                $LayoutObject->Block(
                    Name => "PreferencesGeneric$Block",
                    Data => {
                        %Param,
                        Item         => $Entry->[1],
                        Name         => $Entry->[0],
                        Value        => $Param{ $Entry->[0] },
                        InvalidField => $Param{Errors}->{ $Entry->[0] . 'Invalid' } || '',
                    },
                );
                if ( $Entry->[4] ) {
                    $LayoutObject->Block(
                        Name => "PreferencesGeneric${Block}Required",
                        Data => {
                            Name => $Entry->[0],
                        },
                    );
                }
            }
        }
    }
    return 1;
}

sub _Overview {
    my ( $Self, %Param ) = @_;

    my $LayoutObject = $Kernel::OM->Get('Kernel::Output::HTML::Layout');

    $LayoutObject->Block(
        Name => 'Overview',
        Data => \%Param,
    );

    $LayoutObject->Block( Name => 'ActionList' );
    $LayoutObject->Block(
        Name => 'ActionSearch',
        Data => \%Param,
    );

    my $CustomerCompanyObject = $Kernel::OM->Get('Kernel::System::CustomerCompany');

    # get writable data sources
    my %CustomerCompanySource = $CustomerCompanyObject->CustomerCompanySourceList(
        ReadOnly => 0,
    );

    # only show Add option if we have at least one writable backend
    if ( scalar keys %CustomerCompanySource ) {
        $Param{SourceOption} = $LayoutObject->BuildSelection(
            Data       => { %CustomerCompanySource, },
            Name       => 'Source',
            SelectedID => $Param{Source} || '',
            Class      => 'Modernize',
        );

        $LayoutObject->Block(
            Name => 'ActionAdd',
            Data => \%Param,
        );
    }

    # if there are any registries to search, the table is filled and shown
    if ( $Param{Search} ) {

        # get config object
        my $ConfigObject = $Kernel::OM->Get('Kernel::Config');

        # same Limit as $Self->{CustomerCompanyMap}->{'CustomerCompanySearchListLimit'}
        # smallest Limit from all sources
        my $Limit = 400;
        SOURCE:
        for my $Count ( '', 1 .. 10 ) {
            next SOURCE if !$ConfigObject->Get("CustomerCompany$Count");
            my $CustomerUserMap = $ConfigObject->Get("CustomerCompany$Count");
            next SOURCE if !$CustomerUserMap->{CustomerCompanySearchListLimit};
            if ( $CustomerUserMap->{CustomerCompanySearchListLimit} < $Limit ) {
                $Limit = $CustomerUserMap->{CustomerCompanySearchListLimit};
            }
        }

        my %ListAllItems = $CustomerCompanyObject->CustomerCompanyList(
            Search => $Param{Search},
            Limit  => $Limit + 1,
            Valid  => 0,
        );

        if ( keys %ListAllItems <= $Limit ) {
            my $ListAllItems = keys %ListAllItems;
            $LayoutObject->Block(
                Name => 'OverviewHeader',
                Data => {
                    ListAll => $ListAllItems,
                    Limit   => $Limit,
                },
            );
        }

        my %List = $CustomerCompanyObject->CustomerCompanyList(
            Search => $Param{Search},
            Valid  => 0,
        );

        if ( keys %ListAllItems > $Limit ) {
            my $ListAllItems   = keys %ListAllItems;
            my $SearchListSize = keys %List;

            $LayoutObject->Block(
                Name => 'OverviewHeader',
                Data => {
                    SearchListSize => $SearchListSize,
                    ListAll        => $ListAllItems,
                    Limit          => $Limit,
                },
            );
        }

        $LayoutObject->Block(
            Name => 'OverviewResult',
            Data => \%Param,
        );

        # get valid list
        my %ValidList = $Kernel::OM->Get('Kernel::System::Valid')->ValidList();

        if ( !$ConfigObject->Get( $Param{Source} )->{Params}->{ForeignDB} ) {
            $LayoutObject->Block( Name => 'LocalDB' );
        }

        # if there are results to show
        if (%List) {
            for my $ListKey ( sort { $List{$a} cmp $List{$b} } keys %List ) {

                my %Data = $CustomerCompanyObject->CustomerCompanyGet( CustomerID => $ListKey );
                $LayoutObject->Block(
                    Name => 'OverviewResultRow',
                    Data => {
                        %Data,
                        Search => $Param{Search},
                        Nav    => $Param{Nav},
                    },
                );

                if ( !$ConfigObject->Get( $Param{Source} )->{Params}->{ForeignDB} ) {
                    $LayoutObject->Block(
                        Name => 'LocalDBRow',
                        Data => {
                            Valid => $ValidList{ $Data{ValidID} },
                            %Data,
                        },
                    );
                }

            }
        }

        # otherwise it displays a no data found message
        else {
            $LayoutObject->Block(
                Name => 'NoDataFoundMsg',
                Data => {},
            );
        }
    }

    # if there is nothing to search it shows a message
    else
    {
        $LayoutObject->Block(
            Name => 'NoSearchTerms',
            Data => {},
        );
    }
    return 1;
}

1;
