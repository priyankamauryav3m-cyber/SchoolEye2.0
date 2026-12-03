using System;
using System.Collections.Generic;
using System.ComponentModel.DataAnnotations;

namespace DomainModel.SchoolAdmin
{
    // one row of MstUsers for the User Master grid (V3M_MstUsers_GetList) - never carries the password
    public class UserMasterRow
    {
        public int UserSid { get; set; }
        public string? UserName { get; set; }
        public int UserTypeId { get; set; }
        public string? UserType { get; set; }
        public int? RoleId { get; set; }
        public string? RoleName { get; set; }
        public string? MobileNo { get; set; }
        public string? EmailId { get; set; }
        public DateTime? ValidFrom { get; set; }
        public DateTime? ValidTo { get; set; }
        public bool RequiresTwoFactor { get; set; }
        public bool IsValid { get; set; }
        public string? CreatedBy { get; set; }
        public DateTime? CreatedDate { get; set; }
    }

    public class UserMasterSearch
    {
        [Required, StringLength(10)]
        public string? GroupCode { get; set; }

        [Required, StringLength(10)]
        public string? BranchCode { get; set; }

        // 0 = all roles
        [Range(0, int.MaxValue)]
        public int RoleId { get; set; }

        [StringLength(50)]
        public string? UserName { get; set; }

        // -1 all, 1 active, 0 deactive
        [Range(-1, 1)]
        public int Valid { get; set; } = -1;
    }

    // add (UserSid 0) / update (UserSid > 0); Password blank on update = keep the old one
    public class UserMasterSaveModel
    {
        public const int PasswordMinLength = 6;
        public const int PasswordMaxLength = 30;
        // letters, digits, . _ - (no @: login treats a name with @ as an email)
        public const string UserNamePattern = @"^[A-Za-z0-9._-]{3,50}$";

        [Range(0, int.MaxValue)]
        public int UserSid { get; set; }

        [Required, StringLength(10)]
        public string? GroupCode { get; set; }

        [Required, StringLength(10)]
        public string? BranchCode { get; set; }

        [Required(ErrorMessage = "User name is required.")]
        [RegularExpression(UserNamePattern, ErrorMessage = "User name: 3 to 50 letters / digits / . _ - (no spaces or @).")]
        public string? UserName { get; set; }

        [StringLength(PasswordMaxLength, MinimumLength = PasswordMinLength, ErrorMessage = "Password must be 6 to 30 characters.")]
        public string? Password { get; set; }

        public string? ConfirmPassword { get; set; }

        [Range(1, int.MaxValue, ErrorMessage = "User type is required.")]
        public int UserTypeId { get; set; }

        [Range(1, int.MaxValue, ErrorMessage = "Role is required.")]
        public int RoleId { get; set; }

        [RegularExpression(@"^[6-9]\d{9}$", ErrorMessage = "Enter a valid 10 digit mobile number.")]
        public string? MobileNo { get; set; }

        [EmailAddress(ErrorMessage = "Enter a valid email.")]
        [StringLength(50, ErrorMessage = "Email can be up to 50 characters.")]
        public string? EmailId { get; set; }

        [Required(ErrorMessage = "Valid from is required.")]
        public DateTime? ValidFrom { get; set; }

        [Required(ErrorMessage = "Valid to is required.")]
        public DateTime? ValidTo { get; set; }

        public bool RequiresTwoFactor { get; set; }

        public string? CreatedBy { get; set; }
    }

    public class UserMasterStatusModel
    {
        [Required, StringLength(10)]
        public string? GroupCode { get; set; }

        [Required, StringLength(10)]
        public string? BranchCode { get; set; }

        [Range(1, int.MaxValue, ErrorMessage = "Invalid user.")]
        public int UserSid { get; set; }

        // true = activate, false = deactivate
        public bool IsValid { get; set; }
    }

    public class UserMasterRole
    {
        public int RoleId { get; set; }
        public string? RoleName { get; set; }
        // false: the role has no dashboard, the user cannot log in with it
        public bool CanLogin { get; set; }
    }

    public class UserMasterUserType
    {
        public int UserTypeId { get; set; }
        public string? UserType { get; set; }
    }

    public class UserMasterLookups
    {
        public List<UserMasterRole> Roles { get; set; } = new();
        public List<UserMasterUserType> UserTypes { get; set; } = new();
    }
}
