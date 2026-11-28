// objc_bridge_map_view.m — MKMapView factory and point annotations.
//
// Part of the ObjC bridge (see objc_bridge.m). Compiled without ARC, for
// macOS (AppKit) and iOS (UIKit), like the core.

#include "objc_bridge_internal.h"
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>

void *mkmapview_new(double latitude,
                    double longitude,
                    double latitude_delta,
                    double longitude_delta,
                    long long map_type,
                    int shows_user_location) {
#if TARGET_OS_OSX
    MKMapView *map_view = [[MKMapView alloc] initWithFrame:NSZeroRect];
#else
    MKMapView *map_view = [[MKMapView alloc] initWithFrame:CGRectZero];
#endif
    if (!map_view) return NULL;

    map_view.mapType = (MKMapType)map_type;
    map_view.showsUserLocation = (BOOL)shows_user_location;

    CLLocationCoordinate2D center = CLLocationCoordinate2DMake(latitude, longitude);
    CLLocationDegrees lat_span = latitude_delta > 0.0 ? latitude_delta : 0.18;
    CLLocationDegrees lon_span = longitude_delta > 0.0 ? longitude_delta : 0.18;
    MKCoordinateSpan span = MKCoordinateSpanMake(lat_span, lon_span);
    MKCoordinateRegion region = MKCoordinateRegionMake(center, span);
    [map_view setRegion:region animated:NO];

    return (void *)map_view;
}

void mkmapview_add_annotation(void *map_ptr,
                              double latitude,
                              double longitude,
                              const char *title_cstr,
                              const char *subtitle_cstr) {
    MKMapView *map_view = (MKMapView *)map_ptr;
    if (!map_view) return;

    MKPointAnnotation *annotation = [[MKPointAnnotation alloc] init];
    if (!annotation) return;

    annotation.coordinate = CLLocationCoordinate2DMake(latitude, longitude);

    NSString *title = ap_string_from_cstr(title_cstr);
    if (title && title.length) annotation.title = title;

    NSString *subtitle = ap_string_from_cstr(subtitle_cstr);
    if (subtitle && subtitle.length) annotation.subtitle = subtitle;

    [map_view addAnnotation:annotation];
}

