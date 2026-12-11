namespace ServerWebUI.Components.CommonClass
{
    /// <summary>
    /// In-app notifications for the header bell (e.g. a message sent from View Registration).
    /// Scoped = one instance per user circuit, so a page and the header share it and the bell
    /// updates instantly without any API call or page refresh.
    /// </summary>
    public class NotificationState
    {
        private const int MaxItems = 20;
        private readonly List<NotificationItem> _items = new();
        private readonly object _lock = new();

        public event Action? OnChange;

        // raised when a clickable item (Key set) is clicked in the bell, e.g. "enqtask:15" opens the enquiry task detail
        public event Action<NotificationItem>? OnOpen;

        public IReadOnlyList<NotificationItem> Items
        {
            get { lock (_lock) return _items.ToList(); }
        }

        public int UnreadCount
        {
            get { lock (_lock) return _items.Count(x => !x.IsRead); }
        }

        public void Add(string title, string? message, string icon = "bi-chat-dots")
        {
            lock (_lock)
            {
                _items.Insert(0, new NotificationItem
                {
                    Title = title,
                    Message = message ?? "",
                    Icon = icon,
                    CreatedAt = DateTime.Now
                });
                if (_items.Count > MaxItems)
                    _items.RemoveRange(MaxItems, _items.Count - MaxItems);
            }
            OnChange?.Invoke();
        }

        // item that can be opened from the bell; added only once per key
        public bool AddKeyed(string key, string title, string? message, string icon, DateTime createdAt, bool isRead = false)
        {
            lock (_lock)
            {
                if (_items.Any(x => x.Key == key))
                    return false;
                _items.Add(new NotificationItem
                {
                    Key = key,
                    Title = title,
                    Message = message ?? "",
                    Icon = icon,
                    CreatedAt = createdAt,
                    IsRead = isRead
                });
                var ordered = _items.OrderByDescending(x => x.CreatedAt).Take(MaxItems).ToList();
                _items.Clear();
                _items.AddRange(ordered);
            }
            OnChange?.Invoke();
            return true;
        }

        public void MarkRead(string key)
        {
            lock (_lock)
            {
                var item = _items.FirstOrDefault(x => x.Key == key);
                if (item == null || item.IsRead)
                    return;
                item.IsRead = true;
            }
            OnChange?.Invoke();
        }

        public void Open(NotificationItem item)
        {
            if (!string.IsNullOrEmpty(item.Key))
                OnOpen?.Invoke(item);
        }

        public void MarkAllRead()
        {
            lock (_lock)
            {
                if (_items.All(x => x.IsRead))
                    return;
                foreach (var item in _items)
                    item.IsRead = true;
            }
            OnChange?.Invoke();
        }

        public void Clear()
        {
            lock (_lock) _items.Clear();
            OnChange?.Invoke();
        }
    }

    public class NotificationItem
    {
        public string Title { get; set; } = "";
        public string Message { get; set; } = "";
        public string Icon { get; set; } = "bi-chat-dots";
        public DateTime CreatedAt { get; set; }
        public bool IsRead { get; set; }
        public string? Key { get; set; }
    }
}
