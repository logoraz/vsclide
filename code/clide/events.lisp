(defpackage :clide/events
  (:use :cl)
  (:import-from :clide/base/jsonrpc
                #:jsonrpc-error)
  (:import-from :clide/extension/hooks
                #:save-event)
  (:import-from :clide/base/server
                #:register-method)
  (:import-from :clide/base/hub
                #:hub-server
                #:find-optional-connection
                #:required-string)
  (:import-from :clide/extension/hook-runner
                #:fire-hook)
  (:export #:register-event-methods)
  (:documentation "What the editor tells clide has happened, for the
hooks of the user's config."))

(in-package :clide/events)


;;; Code:
;;;
;;; Requests:
;;;
;;;   events/saved   {path, connectionId?}
;;;       The editor saved the file path; fires a save event, with the
;;;       connection it names if that is open.  The reply is null.

(defun register-event-methods (hub)
  "Register the event methods on the server of HUB."
  (register-method (hub-server hub) "events/saved"
                   (lambda (params)
                     (fire-hook
                      (make-instance
                       'save-event
                       :path (required-string params "path")
                       :ide (handler-case
                                (find-optional-connection hub params)
                              (jsonrpc-error () nil))))
                     nil))
  hub)
