using DomainModel.SchoolMaster;
using System.ComponentModel.DataAnnotations;

namespace DomainModel.Admin
{
    // public Online Registration Form (/online-registration-form).
    // The school is chosen from the Group / Branch dropdown (or comes from the school link); every option carries a
    // server-made key, which is the only input that selects the school on the API.
    public class OnlineRegistrationLinkRequest
    {
        public string? GroupCode { get; set; }
        public string? BranchCode { get; set; }
    }

    public class OnlineRegistrationLinkResult
    {
        public string Link { get; set; } = "";
    }

    // Group dropdown -> Branch dropdown (no codes, only the key of each branch)
    public class OnlineRegistrationSchoolGroup
    {
        public string GroupName { get; set; } = "";
        public List<OnlineRegistrationSchoolBranch> Branches { get; set; } = new();
    }

    public class OnlineRegistrationSchoolBranch
    {
        public string Key { get; set; } = "";
        public string BranchName { get; set; } = "";
    }

    public class OnlineRegistrationKeyRequest
    {
        [Required(ErrorMessage = "Please select the school.")]
        [StringLength(1000, ErrorMessage = "This registration link is not valid.")]
        public string? Key { get; set; }
    }

    public class OnlineRegistrationSubjectsRequest : OnlineRegistrationKeyRequest
    {
        [Required(ErrorMessage = "Please select a stream.")]
        [StringLength(50, ErrorMessage = "Please select a valid stream.")]
        [RegularExpression(@"^[A-Za-z0-9 \-]+$", ErrorMessage = "Please select a valid stream.")]
        public string? StreamCode { get; set; }
    }

    public class OnlineRegistrationSubmitRequest : OnlineRegistrationKeyRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Please select the session.")]
        public long SessionId { get; set; }

        [Required(ErrorMessage = "Please fill the registration form.")]
        public OnlineRegistration? Registration { get; set; }
    }

    // school header + dropdowns of the form (value / text only, nothing else of the masters)
    public class OnlineRegistrationFormInfo
    {
        public string SchoolName { get; set; } = "";
        public string? Address { get; set; }
        public string? Phone { get; set; }
        public string? Email { get; set; }
        public string? LogoPath { get; set; }
        public string? SessionName { get; set; }
        public long DefaultSessionId { get; set; }
        public List<ShareDomain> Sessions { get; set; } = new();
        public List<ShareDomain> Classes { get; set; } = new();
        public List<ShareDomain> Genders { get; set; } = new();
        public List<ShareDomain> MotherTongues { get; set; } = new();
        public List<ShareDomain> Countries { get; set; } = new();
        public List<ShareDomain> Qualifications { get; set; } = new();
        public List<ShareDomain> Occupations { get; set; } = new();
    }

    public class OnlineRegistrationSubjects
    {
        public List<ShareDomain> Compulsory { get; set; } = new();

        // elective groups 1..4 (Subject-2 .. Subject-5 of the form)
        public List<List<ShareDomain>> Electives { get; set; } = new();
    }

    public class OnlineRegistrationSubmitResult
    {
        public string RegistrationNo { get; set; } = "";
    }
}

namespace DomainModel.Admin
{
    // public form: class age criteria check (school from the key, session must be one the form offers)
    public class OnlineRegistrationAgeRequest : OnlineRegistrationKeyRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Please select the session.")]
        public long SessionId { get; set; }

        [Required(ErrorMessage = "Please select the class.")]
        [StringLength(20)]
        public string? ClassCode { get; set; }

        [Required(ErrorMessage = "Please enter the date of birth.")]
        public DateTime? DateOfBirth { get; set; }
    }
}
