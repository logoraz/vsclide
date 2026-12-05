(defpackage :clide/tests/base/slynk-client
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/slynk-wire
                #:sym)
  (:import-from :clide/base/slynk-client
                #:slynk-error
                #:connect-client
                #:close-client
                #:client-call)
  (:import-from :clide/tests/harness/slynk
                #:with-slynk)
  (:documentation "The slynk client."))

(in-package :clide/tests/base/slynk-client)


;;; Code:

(in-suite base-suite)

(defmacro with-client ((client port) &body body)
  "Run BODY with CLIENT connected to the slynk server on PORT."
  `(let ((,client (connect-client "127.0.0.1" ,port)))
     (unwind-protect (progn ,@body)
       (close-client ,client))))

(defun slynk-call (client form)
  "Evaluate the wire FORM in slynk through CLIENT, waiting 20 seconds."
  (client-call client form :timeout 20))

;;; Client tests

(test client-connection-info
  "The server reports the implementation this image runs."
  (with-slynk (port)
    (with-client (client port)
      (let* ((info (slynk-call client (list (sym "slynk:connection-info"))))
             (implementation (getf info :lisp-implementation)))
        (is (string= (lisp-implementation-type)
                     (getf implementation :type)))
        (is (string= (lisp-implementation-version)
                     (getf implementation :version)))))))

(test client-eval
  "Slynk evaluates a string and returns its output and value."
  (with-slynk (port)
    (with-client (client port)
      (destructuring-bind (output value)
          (slynk-call client
                      (list (sym "slynk:eval-and-grab-output") "(+ 1 2)"))
        (is (string= "" output))
        (is (eql 0 (search "3" value)))))))

(test client-abort-is-an-error
  "A server abort becomes a SLYNK-ERROR."
  (with-slynk (port)
    (with-client (client port)
      (signals slynk-error
        (slynk-call client (list (sym "cl:abort")))))))

(test client-closed-refuses-calls
  "After CLOSE-CLIENT, calls signal SLYNK-ERROR."
  (with-slynk (port)
    (let ((client (connect-client "127.0.0.1" port)))
      (close-client client)
      (signals slynk-error
        (slynk-call client (list (sym "slynk:connection-info")))))))

(test client-reports-closing
  "The event function is told when the connection ends."
  (with-slynk (port)
    (let* ((events '())
           (client (connect-client "127.0.0.1" port
                                   :event-fn (lambda (client event)
                                               (declare (ignore client))
                                               (push event events)))))
      (slynk-call client (list (sym "slynk:connection-info")))
      (close-client client)
      (is (member '(:closed "closed by clide") events :test #'equal)))))
