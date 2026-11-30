// Google Maps location picker (page /MapLocation).
// The Maps JavaScript API is loaded once with the key from ServerWebUI appsettings (GoogleMaps:ApiKey).
// .NET is told about every picked point: OnMapPicked(lat, lng), OnAddress(text), OnZoom(zoom), OnMapError(message).
window.seMap = (function () {
    let map = null, marker = null, geocoder = null, dotnet = null, autocomplete = null, loading = null;

    function loadApi(apiKey) {
        if (window.google && window.google.maps && window.google.maps.Map) return Promise.resolve();
        if (loading) return loading;
        loading = new Promise(function (resolve, reject) {
            window.__seMapReady = function () { resolve(); };
            // wrong / restricted key: Google calls this global
            window.gm_authFailure = function () {
                if (dotnet) dotnet.invokeMethodAsync('OnMapError', 'Google Maps key is not valid for this site. Check the API key and its allowed websites.');
            };
            const s = document.createElement('script');
            s.src = 'https://maps.googleapis.com/maps/api/js?key=' + encodeURIComponent(apiKey)
                + '&libraries=places&loading=async&callback=__seMapReady';
            s.async = true;
            s.defer = true;
            s.onerror = function () { loading = null; reject('Google Maps could not be loaded. Check the internet connection.'); };
            document.head.appendChild(s);
        });
        return loading;
    }

    function round(v) { return Math.round(v * 1000000) / 1000000; }

    function picked(latLng, pan) {
        if (!latLng || !marker) return;
        marker.setPosition(latLng);
        if (pan) map.panTo(latLng);
        const lat = round(latLng.lat()), lng = round(latLng.lng());
        if (dotnet) dotnet.invokeMethodAsync('OnMapPicked', lat, lng);
        reverse(latLng);
    }

    function reverse(latLng) {
        if (!geocoder) return;
        geocoder.geocode({ location: latLng }, function (results, status) {
            const text = status === 'OK' && results && results.length ? results[0].formatted_address : '';
            if (dotnet) dotnet.invokeMethodAsync('OnAddress', text);
        });
    }

    async function init(elementId, searchId, dotnetRef, apiKey, lat, lng, zoom) {
        dotnet = dotnetRef;
        try {
            await loadApi(apiKey);
        } catch (e) {
            if (dotnet) dotnet.invokeMethodAsync('OnMapError', String(e));
            return false;
        }
        const el = document.getElementById(elementId);
        if (!el) return false;

        const center = { lat: lat, lng: lng };
        map = new google.maps.Map(el, {
            center: center,
            zoom: zoom,
            mapTypeId: 'roadmap',
            mapTypeControl: false,      // the page has its own Map / Satellite / Terrain buttons
            streetViewControl: false,
            fullscreenControl: true,
            zoomControl: true,
            clickableIcons: false,
            gestureHandling: 'greedy'
        });
        marker = new google.maps.Marker({ position: center, map: map, draggable: true, animation: google.maps.Animation.DROP });
        geocoder = new google.maps.Geocoder();

        map.addListener('click', function (e) { picked(e.latLng, false); });
        marker.addListener('dragend', function (e) { picked(e.latLng, false); });
        map.addListener('zoom_changed', function () { if (dotnet) dotnet.invokeMethodAsync('OnZoom', map.getZoom()); });

        // place search (Places API); without it the page still works with coordinates
        const input = document.getElementById(searchId);
        if (input && google.maps.places && google.maps.places.Autocomplete) {
            autocomplete = new google.maps.places.Autocomplete(input, { fields: ['geometry', 'formatted_address', 'name'] });
            autocomplete.bindTo('bounds', map);
            autocomplete.addListener('place_changed', function () {
                const place = autocomplete.getPlace();
                if (!place || !place.geometry || !place.geometry.location) return;
                if (place.geometry.viewport) map.fitBounds(place.geometry.viewport); else map.setZoom(17);
                picked(place.geometry.location, true);
            });
        }
        reverse(marker.getPosition());
        return true;
    }

    // roadmap / satellite / terrain; satellite with labels = hybrid
    function setType(type, labels) {
        if (!map) return;
        if (type === 'satellite') map.setMapTypeId(labels ? 'hybrid' : 'satellite');
        else map.setMapTypeId(type === 'terrain' ? 'terrain' : 'roadmap');
    }

    function goTo(lat, lng, zoom) {
        if (!map) return;
        const p = new google.maps.LatLng(lat, lng);
        if (zoom) map.setZoom(zoom);
        picked(p, true);
    }

    // search text without picking from the list: first geocoder result
    function search(text) {
        if (!geocoder || !text) return;
        geocoder.geocode({ address: text }, function (results, status) {
            if (status === 'OK' && results && results.length) {
                const g = results[0].geometry;
                if (g.viewport) map.fitBounds(g.viewport);
                picked(g.location, true);
            } else if (dotnet) {
                dotnet.invokeMethodAsync('OnMapError', 'No place found for "' + text + '".');
            }
        });
    }

    function locateMe() {
        if (!navigator.geolocation) {
            if (dotnet) dotnet.invokeMethodAsync('OnMapError', 'This browser cannot share its location.');
            return;
        }
        navigator.geolocation.getCurrentPosition(function (pos) {
            goTo(pos.coords.latitude, pos.coords.longitude, 17);
        }, function () {
            if (dotnet) dotnet.invokeMethodAsync('OnMapError', 'Location permission was denied or is not available.');
        }, { enableHighAccuracy: true, timeout: 10000 });
    }

    async function copy(text) {
        try { await navigator.clipboard.writeText(text); return true; } catch (e) { return false; }
    }

    function dispose() {
        if (autocomplete) google.maps.event.clearInstanceListeners(autocomplete);
        if (map) google.maps.event.clearInstanceListeners(map);
        if (marker) { google.maps.event.clearInstanceListeners(marker); marker.setMap(null); }
        map = marker = autocomplete = null;
        dotnet = null;
    }

    return { init: init, setType: setType, goTo: goTo, search: search, locateMe: locateMe, copy: copy, dispose: dispose };
})();
