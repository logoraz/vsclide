(defpackage :clide/base/hub
  (:use :cl)
  (:import-from :bordeaux-threads-2
                #:make-lock
                #:with-lock-held)
  (:import-from :clide/base/jsonrpc
                #:make-object
                #:raise
                #:+invalid-params+)
  (:import-from :clide/base/slynk-wire
                #:sym
                #:foreign-symbol-p
                #:foreign-symbol-name)
  (:import-from :clide/base/slynk-client
                #:slynk-error
                #:client-open-p
                #:client-call)
  (:import-from :clide/base/server
                #:register-method
                #:broadcast)
  ;; Errors
  (:export #:+not-connected+
           #:+slynk-failure+)
  ;; Hub
  (:export #:hub
           #:make-hub
           #:hub-server
           #:hub-lock
           #:hub-connections
           #:hub-next-id
           #:hub-handlers)
  ;; Connections
  (:export #:ide
           #:make-ide
           #:ide-hub
           #:ide-server
           #:ide-id
           #:ide-name
           #:ide-host
           #:ide-port
           #:ide-lock
           #:ide-load-lock
           #:ide-client
           #:ide-repls
           #:find-connection
           #:find-optional-connection
           #:forget-connection
           #:require-client
           #:register-event-handler
           #:register-ide-method)
  ;; REPL
  (:export #:repl
           #:make-repl
           #:repl-server-id
           #:repl-thread-id
           #:repl-code
           #:repl-package
           #:repl-output
           #:find-repl)
  ;; Parameters and JSON
  (:export #:param
           #:required-string
           #:optional-string
           #:required-integer
           #:optional-integer
           #:json-value
           #:json-array)
  ;; Slynk
  (:export #:notify
           #:require-module)
  (:documentation "What the features that talk to slynk share: the table
of connections, the REPLs of a connection, the reading of parameters and
the notifying of clients."))

(in-package :clide/base/hub)


;;; Code:
;;;
;;; The core features, and the IDE methods in clide/ide, are written
;;; against these.  Nothing here hears of hooks or the user's config.

(defconstant +not-connected+ -32002
  "No slynk connection is open.")

(defconstant +slynk-failure+ -32003
  "Slynk could not be reached or refused the request.")

(defstruct (hub (:constructor make-hub (server)))
  "The connections of the IDE: the server to notify, the table of open
connections by id, and the slynk event handlers they share."
  server
  (lock (make-lock :name "clide-hub"))
  (connections (make-hash-table) :type hash-table)
  (next-id 1 :type integer)
  (handlers (make-hash-table) :type hash-table))

(defclass ide ()
  ((hub :initarg :hub :reader ide-hub)
   (id :initarg :id :reader ide-id)
   (name :initarg :name :reader ide-name)
   (host :initarg :host :reader ide-host)
   (port :initarg :port :reader ide-port)
   (lock :initform (make-lock :name "clide-ide") :reader ide-lock)
   (load-lock :initform (make-lock :name "clide-ide-load")
              :reader ide-load-lock)
   (client :initform nil :accessor ide-client)
   (repls :initform (make-hash-table) :reader ide-repls))
  (:documentation "One connection: its id and name, where it goes, the
slynk client and the REPLs open on it.  The IDE methods take one of
these."))

(defmethod print-object ((ide ide) stream)
  (print-unreadable-object (ide stream :type t)
    (format stream "~d ~a" (ide-id ide) (ide-name ide))))

(defun make-ide (hub id name host port)
  "Return the connection ID, called NAME, of HUB to HOST and PORT."
  (make-instance 'ide :hub hub :id id :name name :host host :port port))

(defun ide-server (ide)
  "Return the server that IDE notifies."
  (hub-server (ide-hub ide)))

(defstruct (repl (:constructor make-repl (server-id thread-id)))
  "A REPL: the slynk channel and thread behind a client side id, and
what its evaluation in progress has had so far, for the eval hooks: the
CODE sent, the PACKAGE of the last prompt and the OUTPUT printed."
  server-id
  thread-id
  (code nil)
  (package nil)
  (output "" :type string))


;;; Parameters and JSON

(defun param (params name)
  "Return the value of NAME in the JSON object PARAMS, or NIL."
  (and (hash-table-p params)
       (values (gethash name params))))

(defun required-string (params name)
  "Return the string parameter NAME, or raise +INVALID-PARAMS+."
  (let ((value (param params name)))
    (if (stringp value)
        value
        (raise +invalid-params+ (format nil "~a must be a string." name)))))

(defun optional-string (params name)
  "Return the string parameter NAME, or NIL when absent or not a string."
  (let ((value (param params name)))
    (and (stringp value) value)))

(defun required-integer (params name)
  "Return the integer parameter NAME, or raise +INVALID-PARAMS+."
  (let ((value (param params name)))
    (if (integerp value)
        value
        (raise +invalid-params+ (format nil "~a must be an integer." name)))))

(defun optional-integer (params name)
  "Return the integer parameter NAME, or NIL when absent or not an
integer."
  (let ((value (param params name)))
    (and (integerp value) value)))

(defun json-value (value)
  "Return VALUE, read from slynk, in a form JSON can carry."
  (typecase value
    (null 'null)
    (string value)
    (number value)
    (keyword (string-downcase (symbol-name value)))
    (symbol (string-downcase (symbol-name value)))
    (t (if (foreign-symbol-p value)
           (foreign-symbol-name value)
           (princ-to-string value)))))

(defun json-array (list)
  "Return LIST as a vector, which JSON writes as an array even if empty."
  (coerce list 'simple-vector))
(defun notify (ide method &rest pairs)
  "Notify every client of METHOD with an object made from PAIRS and the
connectionId of IDE."
  (broadcast (ide-server ide) method
             (apply #'make-object "connectionId" (ide-id ide) pairs)))


;;; Connection

(defun require-client (ide)
  "Return the open slynk client of IDE, or raise +NOT-CONNECTED+."
  (let ((client (with-lock-held ((ide-lock ide))
                  (ide-client ide))))
    (if (and client (client-open-p client))
        client
        (raise +not-connected+ "Not connected to slynk."))))

;; The table of connections

(defun find-connection (hub params)
  "Return the connection of HUB that PARAMS names by connectionId.  With
none named it is the only open connection.  Raise +NOT-CONNECTED+ when
there is none, or the one named is not open, and +INVALID-PARAMS+ when
several are open and none is named."
  (let ((id (optional-integer params "connectionId")))
    (with-lock-held ((hub-lock hub))
      (let ((table (hub-connections hub)))
        (cond (id (or (gethash id table)
                      (raise +not-connected+
                             (format nil "No connection ~d." id))))
              ((zerop (hash-table-count table))
               (raise +not-connected+ "Not connected to slynk."))
              ((= 1 (hash-table-count table))
               (loop :for ide :being :the :hash-values :of table
                     :return ide))
              (t (raise +invalid-params+
                        (format nil "connectionId is needed with ~
                                     several connections."))))))))

(defun find-optional-connection (hub params)
  "Return the connection FIND-CONNECTION would, or NIL when none is open
and PARAMS names none."
  (if (or (optional-integer params "connectionId")
          (plusp (with-lock-held ((hub-lock hub))
                   (hash-table-count (hub-connections hub)))))
      (find-connection hub params)
      nil))

(defun forget-connection (ide)
  "Remove IDE from the table of its hub, and return its client, if any;
the REPLs go with it."
  (let ((hub (ide-hub ide)))
    (with-lock-held ((hub-lock hub))
      (when (eq ide (gethash (ide-id ide) (hub-connections hub)))
        (remhash (ide-id ide) (hub-connections hub))))
    (with-lock-held ((ide-lock ide))
      (prog1 (ide-client ide)
        (setf (ide-client ide) nil)
        (clrhash (ide-repls ide))))))

(defun register-event-handler (hub kind function)
  "Have FUNCTION handle the slynk events of KIND, a keyword, on every
connection of HUB.  It is called in the reader thread with the
connection and the event, and must not block."
  (setf (gethash kind (hub-handlers hub)) function))

(defun require-module (client module)
  "Ask slynk to load MODULE, ignoring failure; the caller checks."
  (handler-case
      (client-call client
                   (list (sym "slynk:slynk-require")
                         (list (sym "quote") (list module)))
                   :timeout 300)
    (slynk-error () nil)))

(defun find-repl (ide params)
  "Return the REPL named by the replId parameter, or raise."
  (let* ((id (required-integer params "replId"))
         (repl (with-lock-held ((ide-lock ide))
                 (gethash id (ide-repls ide)))))
    (or repl
        (raise +invalid-params+ (format nil "No REPL ~d." id)))))

(defun register-ide-method (hub name function)
  "Register NAME on the server of HUB; FUNCTION takes the connection the
request names, and its params."
  (register-method (hub-server hub) name
                   (lambda (params)
                     (funcall function (find-connection hub params) params))))
