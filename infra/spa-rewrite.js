// CloudFront Function (viewer request) on the website behaviour only.
// React Router owns paths such as /events/12 or /bookings: they are not files in
// S3, so serve index.html and let the app route. Files (with a dot) pass through.
function handler(event) {
  var request = event.request;
  var lastSegment = request.uri.split('/').pop();
  if (lastSegment.indexOf('.') === -1) {
    request.uri = '/index.html';
  }
  return request;
}
