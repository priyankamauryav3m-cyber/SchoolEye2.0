namespace ServerWebUI.Components.Common
{
    /// <summary>
    /// Students found by the last search. While the user types or presses Backspace the open list is not closed:
    /// it is filtered by the text in the box, and loaded again only when the text can match other students too.
    /// </summary>
    public class StudentSearchList<T>
    {
        public const int MinLengthToLoad = 3;

        private readonly Func<T, string?> name;
        private readonly Func<T, string?> studentNo;
        private List<T> students = new();
        private string loadedTerm = "";
        private long loadedSessionId;

        public StudentSearchList(Func<T, string?> name, Func<T, string?> studentNo)
        {
            this.name = name;
            this.studentNo = studentNo;
        }

        public void Set(string term, long sessionId, List<T> found)
        {
            students = found;
            loadedTerm = term.Trim();
            loadedSessionId = sessionId;
        }

        public void Clear() => Set("", 0, new());

        public bool IsLoaded(long sessionId) => students.Count > 0 && loadedSessionId == sessionId;

        public List<T> Filter(string? text)
        {
            var term = text?.Trim() ?? "";
            return students.Where(x => Contains(name(x), term) || Contains(studentNo(x), term)).ToList();
        }

        /// <summary>
        /// "charvi" loaded: "charvi s" only narrows it (no call), "charv" can match more students (call needed).
        /// </summary>
        public bool NeedsLoad(string? text, long sessionId)
        {
            var term = text?.Trim() ?? "";
            if (term.Length < MinLengthToLoad)
                return false;
            var narrows = IsLoaded(sessionId) && Contains(term, loadedTerm)
                          && !term.Any(char.IsDigit) && !loadedTerm.Any(char.IsDigit);
            return !narrows;
        }

        private static bool Contains(string? value, string term) =>
            value?.Contains(term, StringComparison.OrdinalIgnoreCase) == true;
    }
}
