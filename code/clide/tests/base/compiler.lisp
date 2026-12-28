(defpackage :clide/tests/base/compiler
  (:use :cl :5am)
  (:import-from :clide/tests/suite
                #:base-suite)
  (:import-from :clide/base/jsonrpc
                #:make-object)
  (:import-from :clide/tests/harness/slynk
                #:slynk-port
                #:session
                #:rpc
                #:result
                #:error-code
                #:with-ide
                #:connect-ide
                #:eval-ide
                #:start-debugging
                #:debug-params
                #:finish-debugging
                #:compile-ide)
  (:documentation "The compiler methods."))

(in-package :clide/tests/base/compiler)


;;; Code:

(in-suite base-suite)

(test compile-good-code
  "Code that compiles cleanly is ok with no notes, and is loaded."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((result (compile-ide session "(defun locutus-good (x) x)"
                               :file "/tmp/locutus-good.lisp")))
      (is (eq t (gethash "ok" result)))
      (is (= 0 (length (gethash "notes" result)))))
    (is (eql 0 (search "7" (gethash "value"
                                    (eval-ide session "(locutus-good 7)")))))))

(test compile-reports-warnings-where-they-are
  "A warning has its severity, message and a position inside the code."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let* ((code "(defun locutus-warn () locutus-undefined-variable)")
           (result (compile-ide session code :position 100
                                             :file "/tmp/locutus-warn.lisp"))
           (note (find "warning" (gethash "notes" result)
                       :key (lambda (note) (gethash "severity" note))
                       :test #'string=)))
      (is (not (null note)))
      (is (search "LOCUTUS-UNDEFINED-VARIABLE"
                  (string-upcase (gethash "message" note))))
      (let ((position (gethash "position" (gethash "location" note))))
        (is (integerp position))
        (is (<= 101 position (+ 101 (length code))))))))

(test compile-gives-frames-a-source
  "A function compiled from a file position has that file, as its buffer,
and a position in its debugger frame."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (compile-ide session "(defun locutus-fail () (error \"locutus\"))"
                 :position 40 :file "/tmp/locutus-fail.lisp")
    (multiple-value-bind (id open) (start-debugging session "(locutus-fail)")
      (let ((location
              (loop :for frame :from 0 :below 6
                    :for details := (result
                                     (rpc session "ide/debug/frame"
                                          (debug-params open "frame" frame)))
                    :for location := (gethash "location" details)
                    :when (and (hash-table-p location)
                               (equal "/tmp/locutus-fail.lisp"
                                      (gethash "buffer" location)))
                      :return location)))
        (is (not (null location)))
        (when location
          (is (integerp (gethash "position" location)))
          (is (<= 41 (gethash "position" location) 100))))
      (finish-debugging session id open))))

(test compile-in-a-package
  "Code is read in the package given."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (eval-ide session "(defpackage :locutus-compile (:use :cl))")
    (let ((result (compile-ide session "(defun locutus-in-package () 1)"
                               :package "LOCUTUS-COMPILE")))
      (is (eq t (gethash "ok" result))))
    (is (eql 0 (search "1" (gethash "value"
                                    (eval-ide
                                     session "(locutus-in-package)"
                                     "LOCUTUS-COMPILE")))))))

(test compile-a-file
  "A file is compiled, and its fasl is named."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((file (format nil "/tmp/locutus-file-~d.lisp" (random 1000000))))
      (with-open-file (out file :direction :output :if-exists :supersede)
        (write-line "(defun locutus-file () 1)" out))
      (unwind-protect
           (let ((result (result (rpc session "ide/compileFile"
                                      (make-object "file" file "load" t)))))
             (is (eq t (gethash "ok" result)))
             (is (stringp (gethash "fasl" result))))
        (ignore-errors (delete-file file))
        (ignore-errors (delete-file (compile-file-pathname file)))))))

(test compile-file-loads-when-asked
  "ide/compileFile loads the fasl only when load is true."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((file (format nil "/tmp/locutus-load-~d.lisp" (random 1000000))))
      (with-open-file (out file :direction :output :if-exists :supersede)
        (write-line "(defun locutus-loaded () 42)" out))
      (unwind-protect
           (flet ((loadedp ()
                    (string= "1" (gethash
                                  "value"
                                  (eval-ide
                                   session
                                   "(if (fboundp 'locutus-loaded) 1 0)")))))
             (result (rpc session "ide/compileFile"
                          (make-object "file" file "load" nil)))
             (is (not (loadedp)))
             (result (rpc session "ide/compileFile"
                          (make-object "file" file "load" t)))
             (is (loadedp)))
        (ignore-errors (delete-file file))
        (ignore-errors (delete-file (compile-file-pathname file)))))))

(test compiler-needs-a-connection
  "Compiling before connecting is a not-connected error."
  (with-ide (session slynk-port)
    (is (= -32002 (error-code
                   (rpc session "ide/compile"
                        (make-object "code" "1" "position" 0)))))
    (is (= -32002 (error-code
                   (rpc session "ide/compileFile"
                        (make-object "file" "/tmp/x.lisp")))))))

(test compile-with-debug-quality
  "Code compiled with a debug quality is loaded and works; a quality out
of range is held to the nearest."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (dolist (debug '(0 3 9))
      (let ((result (compile-ide session "(defun locutus-debug (x) x)"
                                 :file "/tmp/locutus-debug.lisp"
                                 :debug debug)))
        (is (eq t (gethash "ok" result)))
        (is (eql 0 (search "7" (gethash "value"
                                        (eval-ide session
                                                  "(locutus-debug 7)")))))))))

(test compile-file-with-debug-quality
  "A file compiled with a debug quality is compiled, and loaded."
  (with-ide (session slynk-port)
    (connect-ide session slynk-port)
    (let ((file "/tmp/locutus-debug-file.lisp"))
      (with-open-file (out file :direction :output :if-exists :supersede)
        (write-line "(defun locutus-file (x) x)" out))
      (let ((result (result (rpc session "ide/compileFile"
                                 (make-object "file" file "load" t
                                              "debug" 3)))))
        (is (eq t (gethash "ok" result)))
        (is (eql 0 (search "5" (gethash "value"
                                        (eval-ide session
                                                  "(locutus-file 5)")))))))))
