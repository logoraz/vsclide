(defpackage :clide/tests/parent
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:interface-suite)
  (:import-from :clide/parent
                #:wait-for-parent-exit)
  (:documentation "Noticing that the parent process is gone."))

(in-package :clide/tests/parent)


;;; Code:

(in-suite interface-suite)

(test parent-exit-is-the-end-of-input
  "Waiting returns once the input ends, whatever was written first."
  (is (null (wait-for-parent-exit (make-string-input-stream ""))))
  (is (null (wait-for-parent-exit (make-string-input-stream "abc")))))
