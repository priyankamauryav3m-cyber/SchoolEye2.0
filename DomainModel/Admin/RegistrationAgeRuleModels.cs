using System.ComponentModel.DataAnnotations;

namespace DomainModel.Admin
{
    // date of birth check against the Min / Max age of the class in its active Registration Format
    // (Registration Format > Map Class). Age is counted in years + months as on 1 April of the session.
    public class RegistrationAgeCheckRequest
    {
        [Range(1, long.MaxValue, ErrorMessage = "Please select the session.")]
        public long SessionId { get; set; }

        [Required(ErrorMessage = "Please select the class.")]
        [StringLength(20)]
        public string? ClassCode { get; set; }

        [Required(ErrorMessage = "Please enter the date of birth.")]
        public DateTime? DateOfBirth { get; set; }
    }

    public class RegistrationAgeCheckResult
    {
        // false only when the class has an age rule and the age is outside it
        public bool Allowed { get; set; } = true;

        // the class has a Min and / or Max age in an active format of the session
        public bool HasRule { get; set; }

        public string? ClassName { get; set; }
        public DateTime AsOnDate { get; set; }
        public string? AgeText { get; set; }
        public string? RangeText { get; set; }
        public string? Message { get; set; }
    }
}
