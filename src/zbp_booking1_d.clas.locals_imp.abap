CLASS lhc_zr_booking1_d DEFINITION INHERITING FROM cl_abap_behavior_handler.

  PRIVATE SECTION.

    METHODS calcTotPrice FOR DETERMINE ON MODIFY
      IMPORTING keys FOR ZR_BOOKING1_D~calcTotPrice.

    METHODS setBookingDate FOR DETERMINE ON SAVE
      IMPORTING keys FOR ZR_BOOKING1_D~setBookingDate.

    METHODS setBookingNumber FOR DETERMINE ON SAVE
      IMPORTING keys FOR ZR_BOOKING1_D~setBookingNumber.

    METHODS validateCustomer FOR VALIDATE ON SAVE
      IMPORTING keys FOR ZR_BOOKING1_D~validateCustomer.

    METHODS validateConnection FOR VALIDATE ON SAVE
      IMPORTING keys FOR ZR_BOOKING1_D~validateConnection.

ENDCLASS.

CLASS lhc_zr_booking1_d IMPLEMENTATION.

  METHOD calcTotPrice.
    " Read all parent UUIDs
    READ ENTITIES OF ZR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d BY \_Travel
         FIELDS ( TravelUUID )
         WITH CORRESPONDING #( keys )
         RESULT DATA(travels).

    " Trigger Re-Calculation on Root Node
    MODIFY ENTITIES OF ZR_Travel1_D IN LOCAL MODE
           ENTITY zr_travel1_d
           EXECUTE reCalcTotalPrice
           FROM CORRESPONDING #( travels ).
  ENDMETHOD.

  METHOD setBookingDate.
    READ ENTITIES OF ZR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d
         FIELDS ( BookingDate )
         WITH CORRESPONDING #( keys )
         RESULT DATA(bookings).

    DELETE bookings WHERE BookingDate IS NOT INITIAL.
    IF bookings IS INITIAL.
      RETURN.
    ENDIF.

    LOOP AT bookings ASSIGNING FIELD-SYMBOL(<booking>).
      <booking>-BookingDate = cl_abap_context_info=>get_system_date( ).
    ENDLOOP.

    MODIFY ENTITIES OF zR_Travel1_D IN LOCAL MODE
           ENTITY zr_booking1_d
           UPDATE FIELDS ( BookingDate )
           WITH CORRESPONDING #( bookings ).
  ENDMETHOD.

  METHOD setBookingNumber.
    DATA max_bookingid   TYPE /dmo/booking_id.
    DATA bookings_update TYPE TABLE FOR UPDATE ZR_Travel1_D\\zr_booking1_d.

    " Read all travels for the requested bookings
    " If multiple bookings of the same travel are requested, the travel is returned only once.
    READ ENTITIES OF ZR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d BY \_Travel
         FIELDS ( TravelUUID )
         WITH CORRESPONDING #( keys )
         RESULT DATA(travels).

    " Process all affected travels. Read respective bookings for one travel
    LOOP AT travels INTO DATA(travel).
      READ ENTITIES OF ZR_Travel1_D IN LOCAL MODE
           ENTITY zr_travel1_d BY \_Booking
           FIELDS ( BookingID )
           WITH VALUE #( ( %tky = travel-%tky ) )
           RESULT DATA(bookings).

      " find max used bookingID in all bookings of this travel
      max_bookingid = '0000'.
      LOOP AT bookings INTO DATA(booking).
        IF booking-BookingID > max_bookingid.
          max_bookingid = booking-BookingID.
        ENDIF.
      ENDLOOP.

      " Provide a booking ID for all bookings of this travel that have none.
      LOOP AT bookings INTO booking WHERE BookingID IS INITIAL.
        max_bookingid += 1.
        APPEND VALUE #( %tky      = booking-%tky
                        BookingID = max_bookingid )
               TO bookings_update.

      ENDLOOP.
    ENDLOOP.

    " Provide a booking ID for all bookings that have none.
    MODIFY ENTITIES OF ZR_Travel1_D IN LOCAL MODE
           ENTITY zr_booking1_d
           UPDATE FIELDS ( BookingID )
           WITH bookings_update.
  ENDMETHOD.

  METHOD validateCustomer.
    READ ENTITIES OF zR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d
         FIELDS ( CustomerID )
         WITH CORRESPONDING #( keys )
         RESULT DATA(bookings).

    READ ENTITIES OF zR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d BY \_Travel
         FROM CORRESPONDING #( bookings )
         LINK DATA(travel_booking_links).

    DATA customers TYPE SORTED TABLE OF /dmo/customer WITH UNIQUE KEY customer_id.

    " Optimization of DB select: extract distinct non-initial customer IDs
    customers = CORRESPONDING #( bookings DISCARDING DUPLICATES MAPPING customer_id = CustomerID EXCEPT * ).
    DELETE customers WHERE customer_id IS INITIAL.

    IF customers IS NOT INITIAL.
      " Check if customer ID exists
      SELECT FROM /dmo/customer
        FIELDS customer_id
        FOR ALL ENTRIES IN @customers
        WHERE customer_id = @customers-customer_id
        INTO TABLE @DATA(valid_customers).
    ENDIF.

    " Raise message for non existing customer id
    LOOP AT bookings INTO DATA(booking).
      APPEND VALUE #( %tky        = booking-%tky
                      %state_area = 'VALIDATE_CUSTOMER' ) TO reported-zr_booking1_d.

      IF booking-CustomerID IS INITIAL.
        APPEND VALUE #( %tky = booking-%tky ) TO failed-zr_booking1_d.

        APPEND VALUE #(
            %tky                = booking-%tky
            %state_area         = 'VALIDATE_CUSTOMER'
            %msg                = NEW /dmo/cm_flight_messages( textid   = /dmo/cm_flight_messages=>enter_customer_id
                                                               severity = if_abap_behv_message=>severity-error )
            %path               = VALUE #( zR_Travel1_D-%tky = travel_booking_links[
                                                                   KEY id
                                                                   source-%tky = booking-%tky ]-target-%tky )
            %element-CustomerID = if_abap_behv=>mk-on )
               TO reported-zr_booking1_d.

      ELSEIF booking-CustomerID IS NOT INITIAL AND NOT line_exists( valid_customers[
                                                                        customer_id = booking-CustomerID ] ).
        APPEND VALUE #( %tky = booking-%tky ) TO failed-zr_booking1_d.

        APPEND VALUE #(
            %tky                = booking-%tky
            %state_area         = 'VALIDATE_CUSTOMER'
            %msg                = NEW /dmo/cm_flight_messages( textid      = /dmo/cm_flight_messages=>customer_unkown
                                                               customer_id = booking-customerId
                                                               severity    = if_abap_behv_message=>severity-error )
            %path               = VALUE #(
                zR_Travel1_D-%tky = travel_booking_links[ KEY id
                                                          source-%tky = booking-%tky ]-target-%tky )
            %element-CustomerID = if_abap_behv=>mk-on )
               TO reported-zr_booking1_d.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD validateConnection.
    READ ENTITIES OF zR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d
         FIELDS ( Bookingid AirlineID ConnectionID FlightDate )
         WITH CORRESPONDING #( keys )
         RESULT DATA(bookings).

    READ ENTITIES OF zR_Travel1_D IN LOCAL MODE
         ENTITY zr_booking1_d BY \_travel
         FROM CORRESPONDING #( bookings )
         LINK DATA(travel_booking_link).

    LOOP AT bookings ASSIGNING FIELD-SYMBOL(<booking>).
      APPEND VALUE #( %tky        = <booking>-%tky
                      %state_area = 'VALIDATE_CONNECTION' )
             TO reported-zr_booking1_d.

      IF <booking>-AirlineID IS INITIAL.
        APPEND VALUE #( %tky = <booking>-%tky ) TO failed-zr_booking1_d.

        APPEND VALUE #(
            %tky                  = <booking>-%tky
            %state_area           = 'VALIDATE_CONNECTION'
            %msg                  = NEW /dmo/cm_flight_messages( textid   = /dmo/cm_flight_messages=>enter_airline_id
                                                                 severity = if_abap_behv_message=>severity-error )
            %path                 = VALUE #(
                zr_travel1_d-%tky = travel_booking_link[ KEY id
                                                         source-%tky = <booking>-%tky ]-target-%tky )
            %element-connectionID = if_abap_behv=>mk-on )
               TO reported-zr_booking1_d.
      ENDIF.

      IF <booking>-FlightDate IS INITIAL.
        APPEND VALUE #( %tky = <booking>-%tky ) TO failed-zr_booking1_d.

        APPEND VALUE #(
            %tky                = <booking>-%tky
            %state_area         = 'VALIDATE_CONNECTION'
            %msg                = NEW /dmo/cm_flight_messages( textid   = /dmo/cm_flight_messages=>enter_flight_date
                                                               severity = if_abap_behv_message=>severity-error )
            %path               = VALUE #(
                zr_travel1_d-%tky = travel_booking_link[ KEY id
                                                         source-%tky = <booking>-%tky ]-target-%tky )
            %element-flightDate = if_abap_behv=>mk-on )
               TO reported-zr_booking1_d.
      ENDIF.

      IF     <booking>-AirlineID    IS NOT INITIAL
         AND <booking>-ConnectionID IS NOT INITIAL
         AND <booking>-FlightDate   IS NOT INITIAL.

        SELECT SINGLE carrier_id, connection_id, flight_date
          FROM /dmo/flight
          WHERE carrier_id    = @<booking>-AirlineID
            AND connection_id = @<booking>-ConnectionID
            AND flight_date   = @<booking>-FlightDate
                                                             " TODO: variable is assigned but never used (ABAP cleaner)
          INTO @DATA(flight).
        IF sy-subrc <> 0.
          APPEND VALUE #( %tky = <booking>-%tky ) TO failed-zr_booking1_d.

          APPEND VALUE #( %tky                  = <booking>-%tky
                          %state_area           = 'VALIDATE_CONNECTION'
                          %msg                  = NEW /dmo/cm_flight_messages(
                                                          textid      = /dmo/cm_flight_messages=>no_flight_exists
                                                          carrier_id  = <booking>-AirlineID
                                                          flight_date = <booking>-FlightDate
                                                          severity    = if_abap_behv_message=>severity-error )
                          %path                 = VALUE #(
                              zr_travel1_d-%tky = travel_booking_link[ KEY id
                                                                       source-%tky = <booking>-%tky ]-target-%tky )
                          %element-flightDate   = if_abap_behv=>mk-on
                          %element-airlineId    = if_abap_behv=>mk-on
                          %element-connectionId = if_abap_behv=>mk-on )
                 TO reported-zr_booking1_d.
        ENDIF.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.

*"* use this source file for the definition and implementation of
*"* local helper classes, interface definitions and type
*"* declarations
