(defpackage :clide/elisp/reader
  (:use :cl)
  (:import-from :clide/sexp/node
                #:make-node
                #:make-problem)
  (:export #:scan
           #:number-text-p)
  (:documentation "Emacs Lisp text read into nodes, without evaluating it.

It knows what Emacs Lisp writes: ; comments, ?a and ?\\C-a characters,
[ ] vectors and #s( ) records, :keywords, and the prefixes ' ` , ,@ and
#'.  It is tolerant: text that breaks off, or closes what was never
open, is a node and a problem and never an error.  The nodes are those
of clide/sexp/node."))

(in-package :clide/elisp/reader)


;;; Code:

(defvar *text* "" "The text being scanned.")
(defvar *at* 0 "Where the scan is in *TEXT*.")
(defvar *problems* '() "The problems met, latest first.")

(defparameter *prefixes* '("#'" ",@" "'" "`" ",")
  "What quotes the form after it, longest first.")

(defun peek (&optional (ahead 0))
  "Return the character AHEAD of the scan, or NIL at the end."
  (let ((index (+ *at* ahead)))
    (and (< index (length *text*)) (char *text* index))))

(defun problem (kind &optional (position *at*))
  "Note the problem KIND at POSITION."
  (push (make-problem position kind) *problems*))

(defun whitespace-p (char)
  "True when CHAR is whitespace."
  (and char (member char '(#\Space #\Tab #\Newline #\Return #\Page)) t))

(defun delimiter-p (char)
  "True when CHAR ends a symbol or a number."
  (or (null char) (whitespace-p char) (find char "()[]\"';`,")))

(defun closer-p (char)
  "True when CHAR closes a list or a vector."
  (and char (find char ")]") t))

(defun starts-with (string)
  "True when the text at the scan begins with STRING."
  (let ((end (+ *at* (length string))))
    (and (<= end (length *text*))
         (string= string *text* :start2 *at* :end2 end))))


;;; Numbers

(defun digits-from (text start radix)
  "Return the position after the digits of RADIX that TEXT has at START."
  (or (position-if-not (lambda (char) (digit-char-p char radix))
                       text :start start)
      (length text)))

(defun exponent-end (text start)
  "Return where the exponent of TEXT that starts after its e at START
ends, or NIL when it is none: +INF and NaN count."
  (cond ((and (<= (+ start 4) (length text))
              (string= "+INF" text :start2 start :end2 (+ start 4)))
         (+ start 4))
        ((and (<= (+ start 4) (length text))
              (string= "+NaN" text :start2 start :end2 (+ start 4)))
         (+ start 4))
        (t
         (let ((i (if (and (< start (length text))
                           (find (char text start) "+-"))
                      (1+ start)
                      start)))
           (let ((end (digits-from text i 10)))
             (and (> end i) end))))))

(defun real-text-p (text radix)
  "True when TEXT is a number written in RADIX, with no prefix: an
integer, which may end in a point, or a float."
  (let ((i 0)
        (n (length text))
        (count 0))
    (when (and (< i n) (find (char text i) "+-"))
      (incf i))
    (let ((end (digits-from text i radix)))
      (incf count (- end i))
      (setf i end))
    (when (and (= radix 10) (< i n) (char= (char text i) #\.))
      (let ((end (digits-from text (1+ i) radix)))
        (incf count (- end i 1))
        (setf i end)))
    (when (and (= radix 10) (plusp count) (< i n)
               (find (char text i) "eE"))
      (let ((end (exponent-end text (1+ i))))
        (if end
            (setf i end)
            (return-from real-text-p nil))))
    (and (plusp count) (= i n))))

(defun number-text-p (text)
  "True when TEXT is a number: an integer or a float, with the prefixes
#x, #o, #b and #NNr of radix."
  (let ((radix 10)
        (start 0))
    (when (and (> (length text) 2) (char= (char text 0) #\#))
      (let ((marker (char-downcase (char text 1))))
        (case marker
          (#\x (setf radix 16 start 2))
          (#\o (setf radix 8 start 2))
          (#\b (setf radix 2 start 2))
          (t (let ((r (position #\r text :test #'char-equal)))
               (when (and r (> r 1)
                          (every #'digit-char-p (subseq text 1 r))
                          (<= 2 (parse-integer text :start 1 :end r) 36))
                 (setf radix (parse-integer text :start 1 :end r)
                       start (1+ r))))))))
    (and (plusp (length text))
         (or (/= start 0) (char/= (char text 0) #\#))
         (< start (length text))
         (real-text-p (subseq text start) radix))))


;;; Skipped input

(defun skipped (start detail)
  "Return the node of skipped input from START to the scan, of DETAIL."
  (make-node :skipped start *at* '() detail))

(defun read-line-comment ()
  "Read a ; comment, or a #! line, up to the end of its line."
  (let ((start *at*))
    (loop :while (and (peek) (char/= (peek) #\Newline))
          :do (incf *at*))
    (skipped start :line-comment)))

(defun comment-ahead-p ()
  "True when a comment starts at the scan."
  (or (eql (peek) #\;)
      (and (starts-with "#!") (zerop *at*))))

(defun read-trivia ()
  "Skip whitespace and read the comments at the scan, as a list of nodes."
  (let ((nodes '()))
    (loop
      (loop :while (whitespace-p (peek))
            :do (incf *at*))
      (if (comment-ahead-p)
          (push (read-line-comment) nodes)
          (return)))
    (nreverse nodes)))

(defun datum-ahead-p ()
  "True when a form starts at the scan."
  (let ((char (peek)))
    (and char (not (closer-p char)))))


;;; Forms

(defun read-string ()
  "Read the string at the scan."
  (let ((start *at*))
    (incf *at*)
    (loop
      (let ((char (peek)))
        (cond ((null char)
               (problem :unterminated-string start)
               (return))
              ((char= char #\\)
               (incf *at* 2))
              ((char= char #\")
               (incf *at*)
               (return))
              (t (incf *at*)))))
    (setf *at* (min *at* (length *text*)))
    (make-node :string start *at* '() nil)))

(defun read-children ()
  "Read the forms and comments at the scan, up to a closer or the end."
  (let ((children '()))
    (loop
      (setf children (revappend (read-trivia) children))
      (if (datum-ahead-p)
          (push (read-datum) children)
          (return)))
    (nreverse children)))

(defun read-container (kind opener-length closer)
  "Read a list or vector of KIND from the scan: OPENER-LENGTH characters
open it and CLOSER, a character, closes it."
  (let ((start *at*))
    (incf *at* opener-length)
    (let ((children (read-children))
          (char (peek)))
      (cond ((null char)
             (problem :unterminated-list start))
            ((char= char closer)
             (incf *at*))
            (t
             (problem :mismatched-closer)
             (incf *at*)))
      (make-node kind start *at* children nil))))

(defun prefix-at ()
  "Return the prefix that quotes the form at the scan, or NIL."
  (find-if #'starts-with *prefixes*))

(defun read-quote (prefix)
  "Read PREFIX and the form it quotes."
  (let ((start *at*))
    (incf *at* (length prefix))
    (let ((children (read-trivia)))
      (if (datum-ahead-p)
          (setf children (append children (list (read-datum))))
          (problem :missing-form))
      (make-node :quote start *at* children prefix))))

(defun read-escape-body ()
  "Read one character of a ? literal, or the escape that stands for it."
  (cond ((eql (peek) #\\) (read-escape))
        ((peek) (incf *at*))))

(defun read-escape ()
  "Read the escape at the scan: \\n, \\C-a, \\^a, \\x41, \\101 or \\N{...}."
  (incf *at*)
  (let ((char (peek)))
    (cond ((null char))
          ((and (find char "CMSHsA") (eql (peek 1) #\-))
           (incf *at* 2)
           (read-escape-body))
          ((char= char #\^)
           (incf *at*)
           (read-escape-body))
          ((find char "xuU")
           (incf *at*)
           (loop :while (and (peek) (digit-char-p (peek) 16))
                 :do (incf *at*)))
          ((char= char #\N)
           (incf *at*)
           (when (eql (peek) #\{)
             (let ((end (position #\} *text* :start *at*)))
               (setf *at* (if end (1+ end) (length *text*))))))
          ((digit-char-p char 8)
           (loop :repeat 3
                 :while (and (peek) (digit-char-p (peek) 8))
                 :do (incf *at*)))
          (t (incf *at*)))))

(defun read-character ()
  "Read the character ?a, or ?\\n, at the scan."
  (let ((start *at*))
    (incf *at*)
    (read-escape-body)
    (make-node :character start *at* '() nil)))

(defun read-token-end ()
  "Return where the symbol or number at the scan ends; a backslash
makes the character after it part of it."
  (let ((i *at*))
    (loop :for char := (and (< i (length *text*)) (char *text* i))
          :while (and char (not (delimiter-p char)))
          :do (incf i (if (char= char #\\) 2 1)))
    (min i (length *text*))))

(defun read-atom ()
  "Read the token at the scan as a number, a keyword or a symbol."
  (let* ((start *at*)
         (end (max (read-token-end) (1+ start)))
         (text (subseq *text* start (min end (length *text*)))))
    (setf *at* (min end (length *text*)))
    (make-node (cond ((number-text-p text) :number)
                     ((and (> (length text) 1) (char= (char text 0) #\:))
                      :keyword)
                     (t :symbol))
               start *at* '() nil)))

(defun read-datum ()
  "Read the form at the scan."
  (let ((char (peek))
        (prefix (prefix-at)))
    (cond ((char= char #\") (read-string))
          ((char= char #\() (read-container :list 1 #\)))
          ((char= char #\[) (read-container :vector 1 #\]))
          (prefix (read-quote prefix))
          ((char= char #\?) (read-character))
          ((starts-with "#s(") (read-container :vector 3 #\)))
          (t (read-atom)))))

(defun scan (text &key features)
  "Scan TEXT as Emacs Lisp.  Return the top-level nodes, comments among
them, and the problems met, as two values.  FEATURES mean nothing to
Emacs Lisp and are ignored."
  (declare (ignore features))
  (let ((*text* text)
        (*at* 0)
        (*problems* '())
        (nodes '()))
    (loop
      (setf nodes (revappend (read-trivia) nodes))
      (cond ((null (peek))
             (return))
            ((closer-p (peek))
             (problem :unexpected-closer)
             (push (make-node :skipped *at* (1+ *at*) '() nil) nodes)
             (incf *at*))
            (t (push (read-datum) nodes))))
    (values (nreverse nodes) (nreverse *problems*))))
